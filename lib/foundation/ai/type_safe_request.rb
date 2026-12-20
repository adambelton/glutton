require "faraday/adapter/net_http"
require "bigdecimal"

module Foundation
  module AI
    class TypeSafeRequest
      PROVIDER = :typesafe
      JEV_1_14 = "jev-1.14.0".freeze
      ENDPOINT = "https://api.typesafe.ai".freeze
      INPUT_TOKEN_PRICE_USD = BigDecimal("0.000000042")
      READ_TIMEOUT_SECONDS = 60
      REQUEST_TIMEOUT_SECONDS = 90
      SCOPE = :glutton_type_safe_request
      STATUS_REASONS = { 401 => :authentication, 403 => :authentication, 404 => :not_found, 413 => :too_large, 429 => :rate_limited }.freeze

      attr_reader :request, :response, :request_sent, :reason, :maximum_response_bytes

      def initialize(settings:, request_timeout_seconds: REQUEST_TIMEOUT_SECONDS)
        @settings = settings.slice("maximum_requests", "maximum_cost_usd", "maximum_request_bytes", "maximum_response_bytes")
        @request_timeout_seconds = request_timeout_seconds
        @budget = RequestBudget.new(maximum_requests: settings.fetch("maximum_requests"),
          maximum_cost_usd: settings.fetch("maximum_cost_usd"), maximum_request_bytes: settings.fetch("maximum_request_bytes"),
          input_token_price_usd: INPUT_TOKEN_PRICE_USD)
        @maximum_response_bytes = settings.fetch("maximum_response_bytes")
        @request_sent = false
      end

      def configuration(declared_model: nil)
        @settings.transform_values { |value| value.is_a?(BigDecimal) ? value.to_f : value }.merge(
          "input_token_price_usd" => INPUT_TOKEN_PRICE_USD.to_f, "read_timeout_seconds" => READ_TIMEOUT_SECONDS,
          "request_timeout_seconds" => @request_timeout_seconds, "model" => @request&.fetch("model") || declared_model
        )
      end

      def raw_usage
        @response.fetch("usage")
      end

      def answer_snapshot(question_id)
        @response.fetch("answers").fetch(question_id)
      end

      def judge(specialist, state:, questions:, execution:)
        native_questions = questions.transform_values do |question|
          question.merge("type" => { "noul" => :probability }.fetch(question.fetch("type")))
        end
        run do |context|
          execution.run { specialist.judge(state, questions: native_questions, context:) }
        end
      end

      def run
        previous = Thread.current[SCOPE]
        Thread.current[SCOPE] = self
        context = RubyLLM.context do |config|
          config.faraday_adapter = Adapter
          config.typesafe_api_base = ENDPOINT
          config.connect_timeout = 5
          config.request_timeout = READ_TIMEOUT_SECONDS
          config.max_retries = 0
        end
        yield(context).tap { @budget.reconcile(input_tokens: raw_usage.fetch("input_tokens")) }
      ensure
        Thread.current[SCOPE] = previous
      end

      def serialize(payload, token:)
        @request_sent = false
        @request, @response, @reason = nil, nil, nil
        reject_admission(:configuration) if token.blank? || token.match?(/[\r\n]/)

        serialized = JSON.generate(payload)
        @request_bytes = serialized.bytesize
        rejection = @budget.rejection_for(bytes: @request_bytes)
        reject_admission(rejection) if rejection

        @request = JSON.parse(serialized)
        serialized
      end

      def dispatch
        @request_sent = true
        @budget.reserve(bytes: @request_bytes)
        Timeout.timeout(@request_timeout_seconds) { yield }
      rescue Timeout::Error, Errno::ETIMEDOUT
        raise Faraday::TimeoutError, "TypeSafe request timed out", cause: nil
      end

      def interpret(response, tracker:)
        @response = Compatibility::SystemOneResponse.parse(response.body)
        usage = Compatibility::SystemOneResponse.usage(@response)
        unless @response.is_a?(Hash)
          reject_response(:invalid_response, response)
        end
        if @response["model"] != @request.fetch("model")
          tracker.observe_tokens(usage) if usage
          reject_response(:unsupported_model, response, error_class: Errors::UnpricedModelResponse)
        end
        reject_response(:invalid_response, response) unless usage
        unless Compatibility::SystemOneResponse.valid_answers?(@response, questions: @request.fetch("questions"))
          tracker.observe_tokens(usage)
          reject_response(:invalid_response, response)
        end
        response.env.body = @response
        response
      rescue JSON::ParserError, EncodingError
        reject_response(:invalid_response, response)
      end

      def reject_status(response)
        reason = STATUS_REASONS.fetch(response.status, :http_error)
        error_class = response.status == 429 ? RubyLLM::RateLimitError : RubyLLM::Error
        reject_response(reason, response, error_class:)
      end

      def reject_response(reason, response, error_class: RubyLLM::Error)
        @reason = reason
        raise error_class.new("TypeSafe request failed (#{reason})", response:, redact: true), cause: nil
      end

      def input_cost(tokens)
        @budget.input_cost(tokens)
      end

      private

      def reject_admission(reason)
        @reason = reason
        raise RubyLLM::ConfigurationError, "TypeSafe request admission failed (#{reason})", cause: nil
      end

      # Keep TLS and phase timeouts in Faraday. Its standard synchronous path
      # buffers the whole body, so only this method replaces its read loop.
      class Adapter < Faraday::Adapter::NetHttp
        private

        def perform_request(http, env)
          policy = env.request.context.fetch(SCOPE)
          policy.dispatch do
            http.start do |connection|
              connection.request(create_request(env)) do |response|
                save_http_response(env, response)
                env.response_body = read_bounded(response, env, policy)
              end
            end
          end
          env.response.finish(env)
        end

        def read_bounded(response, env, policy)
          unless env.status.between?(200, 299)
            env.response.finish(env)
            policy.reject_status(env.response)
          end

          limit = policy.maximum_response_bytes
          if response["Content-Length"].to_i > limit
            env.response.finish(env)
            policy.reject_response(:too_large, env.response)
          end
          body = +""
          response.read_body do |chunk|
            if body.bytesize + chunk.bytesize > limit
              env.response.finish(env)
              policy.reject_response(:too_large, env.response)
            end
            body << chunk
          end
          body
        end
      end

      # Keep the wire checks next to native rendering, ahead of usage finalization.
      module WireChecks
        def post(url, payload, usage: nil, **options, &block)
          return super unless config.faraday_adapter == Adapter

          policy = Thread.current[SCOPE]
          raise RubyLLM::ConfigurationError, "TypeSafe compatibility requires an active request" unless policy

          serialized = policy.serialize(payload, token: config.typesafe_api_key)
          response = super(url, serialized, usage:, **options) do |request|
            request.headers["Content-Type"] = "application/json"
            request.headers["Accept"] = "application/json"
            request.headers["User-Agent"] = ProviderRequest::USER_AGENT
            request.options.write_timeout = 10
            request.options.context[SCOPE] = policy
            request.options.context[RubyLLM::Transport::JsonResponse::RAW_KEY] = true
            block&.call(request)
          end
          policy.interpret(response, tracker: usage)
        end
      end
    end
  end
end
