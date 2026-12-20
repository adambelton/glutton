require "faraday/adapter/net_http"
require "timeout"

module Foundation
  module AI
    class OpenAIResponsesRequest
      SCOPE = :glutton_open_ai_responses_request

      attr_reader :request, :result

      def initialize(schema:)
        @schema = schema
      end

      def run(chat:, input:)
        previous = Fiber[SCOPE]
        Fiber[SCOPE] = self
        chat.before_request do |payload|
          payload[:input] = input
          payload.delete(:stream)
          payload.delete(:include)
        end
        yield
      ensure
        Fiber[SCOPE] = previous
      end

      def interpret(response, tracker:, payload:)
        @request = payload.deep_stringify_keys
        body = response.body
        @result = if body.is_a?(Hash) && Compatibility::OpenAIResponses.valid_usage?(body["usage"])
          model = body["model"]
          Compatibility::OpenAIResponses.structured_result(body, schema: @schema)
        end
        response.env[RubyLLMInstrumentation::RETURNED_MODEL_FOR_PRICING] = model.is_a?(String) ? model : ""
        return if @result.present?

        tracker.observe_tokens(Compatibility::OpenAIResponses.reliable_usage(body))
        raise RubyLLM::Error.new("Invalid structured Responses result", response:, redact: true), cause: nil
      end

      class Adapter < Faraday::Adapter::NetHttp
        REQUEST_TIMEOUT_SECONDS = 60
        WRITE_TIMEOUT_SECONDS = 60

        def call(env)
          env.request.write_timeout = WRITE_TIMEOUT_SECONDS
          super
        end

        private

        def perform_request(http, env)
          Timeout.timeout(REQUEST_TIMEOUT_SECONDS) { super }
        end
      end

      # RubyLLM has already handled HTTP errors and decoded the JSON envelope,
      # but the native protocol has yet to normalize content and finish usage.
      module WireChecks
        def post(url, payload, usage: nil, **options, &block)
          response = super
          request = Fiber[SCOPE]
          return response unless request && url == "responses"

          # Native HTTP failures have already raised. RubyLLM also returns
          # redirects, which cannot establish a successful synthesis response.
          unless response.status.between?(200, 299)
            raise RubyLLM::Error.new("Unexpected Responses HTTP status", response:, redact: true), cause: nil
          end
          request.interpret(response, tracker: usage, payload:)
          response
        end
      end
    end
  end
end
