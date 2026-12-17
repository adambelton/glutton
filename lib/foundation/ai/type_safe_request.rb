require "faraday/adapter/net_http"

module Foundation
  module AI
    # Opt-in System One wire policy. RubyLLM still renders the request, resolves
    # the model, tracks attempts and parses the typed judgment.
    class TypeSafeRequest
      CONFIGURATION = JSON.parse(Rails.root.join("config/typesafe.json").read).freeze
      SCOPE = :glutton_type_safe_request
      STATUS_REASONS = { 401 => :authentication, 403 => :authentication, 404 => :not_found, 413 => :too_large, 429 => :rate_limited }.freeze

      class Error < RubyLLM::Error
        attr_reader :reason

        def initialize(reason, response: nil)
          @reason = reason
          super("TypeSafe request failed (#{reason})", response:, redact: true)
        end
      end

      attr_reader :request, :response, :request_sent

      def self.current
        Fiber[SCOPE]
      end

      def initialize(settings:)
        @settings = settings
        @requests = 0
        @cost = 0.0
        @request_sent = false
      end

      def run
        previous = Fiber[SCOPE]
        Fiber[SCOPE] = self
        context = RubyLLM.context do |config|
          config.faraday_adapter = Adapter
          config.typesafe_api_base = "https://api.typesafe.ai"
          config.connect_timeout = 5
          config.request_timeout = @settings.fetch("read_timeout_seconds")
          config.max_retries = 0
        end
        yield context
      ensure
        Fiber[SCOPE] = previous
      end

      def serialize(payload, token:)
        @request_sent = false
        @request, @response = nil, nil
        fail_request(:configuration) if token.blank? || token.match?(/[\r\n]/)
        serialized = JSON.generate(payload)
        bytes = serialized.bytesize
        fail_request(:too_large) if bytes > @settings.fetch("maximum_request_bytes")
        fail_request(:request_limit) if @requests >= @settings.fetch("maximum_requests")
        @allowance = input_cost(bytes * 2 + 4096)
        fail_request(:budget_exceeded) if @cost + @allowance > @settings.fetch("maximum_cost_usd")

        @request = JSON.parse(serialized)
        serialized
      end

      def dispatch
        @request_sent = true
        @requests += 1
        @cost += @allowance
        Timeout.timeout(@settings.fetch("request_timeout_seconds")) { yield }
      rescue Timeout::Error, Errno::ETIMEDOUT
        fail_request(:timeout)
      end

      def read_response(http_response, env)
        status = http_response.code.to_i
        reject_response(STATUS_REASONS.fetch(status, :http_error), env) unless status.between?(200, 299)

        maximum_bytes = @settings.fetch("maximum_response_bytes")
        reject_response(:too_large, env) if http_response["Content-Length"].to_i > maximum_bytes
        body = +""
        http_response.read_body do |chunk|
          reject_response(:too_large, env) if body.bytesize + chunk.bytesize > maximum_bytes
          body << chunk
        end
        @response = JSON.parse(body, object_class: ProviderRequest::UniqueJsonObject)
        validate_response(env)
        @cost += input_cost(@response.fetch("usage").fetch("input_tokens")) - @allowance
        @response
      rescue JSON::ParserError, EncodingError
        reject_response(:invalid_response, env)
      end

      def input_cost(tokens)
        tokens * @settings.fetch("input_token_price_usd")
      end

      private

      def validate_response(env)
        reject_response(:invalid_response, env) unless @response.is_a?(Hash)
        reject_response(:unsupported_model, env) unless @response["model"] == @request.fetch("model")

        usage = @response["usage"]
        unless usage.is_a?(Hash) && %w[input_tokens output_tokens].all? { |key| usage[key].is_a?(Integer) && usage[key] >= 0 }
          reject_response(:invalid_response, env)
        end

        questions = @request.fetch("questions")
        answers = @response["answers"]
        return if answers.is_a?(Hash) && answers.keys.sort == questions.keys.sort &&
          questions.all? { |id, question| valid_answer?(answers.fetch(id), question) }

        tracker = env.request.context.fetch(RubyLLM::Transport::UsageMiddleware::CONTEXT_KEY)
        tracker.observe_tokens(RubyLLM::Tokens.new(input: usage.fetch("input_tokens"), output: usage.fetch("output_tokens")))
        reject_response(:invalid_response, env)
      end

      def valid_answer?(answer, question)
        type = question.fetch("type")
        return false unless answer.is_a?(Hash) && answer["type"] == type

        case type
        when "noul"
          probability?(answer["noul"])
        when "choice"
          options = question.fetch("criteria")
          probabilities = answer["probabilities"]
          options.key?(answer["choice"]) && probabilities.is_a?(Hash) &&
            probabilities.keys.sort == options.keys.sort && probabilities.values.all? { |value| probability?(value) }
        else
          false
        end
      end

      def probability?(value)
        value.is_a?(Numeric) && value.finite? && value.between?(0, 1)
      end

      def fail_request(reason)
        raise Error.new(reason), cause: nil
      end

      def reject_response(reason, env)
        env.response.finish(env)
        raise Error.new(reason, response: env.response), cause: nil
      end

      # Faraday's normal Net::HTTP adapter buffers the entire body. Keep its
      # TLS and timeout configuration, but cap reads before JSON interpretation.
      class Adapter < Faraday::Adapter::NetHttp
        private

        def perform_request(http, env)
          policy = env.request.context.fetch(SCOPE)
          policy.dispatch do
            http.start do |connection|
              connection.request(create_request(env)) do |response|
                save_http_response(env, response)
                env.response_body = policy.read_response(response, env)
              end
            end
          end
          env.response.finish(env)
        end
      end

      # The pinned protocol calls Connection#post with the rendered payload.
      # Admit the exact serialized bytes before native usage starts an attempt.
      module WireAdmission
        def post(url, payload, **options, &block)
          return super unless config.faraday_adapter == Adapter

          policy = TypeSafeRequest.current
          serialized = policy.serialize(payload, token: config.typesafe_api_key)
          super(url, serialized, **options) do |request|
            request.headers["Content-Type"] = "application/json"
            request.headers["Accept"] = "application/json"
            request.headers["User-Agent"] = ProviderRequest::USER_AGENT
            request.options.write_timeout = 10
            request.options.context[SCOPE] = policy
            block&.call(request)
          end
        end
      end
    end
  end
end
