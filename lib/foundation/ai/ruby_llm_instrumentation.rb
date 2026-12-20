module Foundation
  module AI
    module RubyLLMInstrumentation
      RETURNED_MODEL_FOR_PRICING = :glutton_returned_model_for_pricing

      # RubyLLM emits a chat event per fallback candidate. This boundary covers
      # one model round including its fallback candidates, before tools run.
      module ChatRounds
        def generate(...)
          scope = ExecutionContext.current
          return super unless scope

          scope.invoke(provider: provider.slug, model: model_id) do
            super.tap do |result|
              ExecutionContext.invocation.record_output { result.content }
            end
          end
        end
      end

      # UsageMiddleware starts a tracker entry inside Faraday's retry loop.
      # Instrumentation events only expose completed usage and no entry ID.
      # Bind the native entry to a durable row here, without patching transport.
      module Attempts
        def start
          invocation = ExecutionContext.invocation
          return super unless invocation

          super.tap do |entry|
            (@foundation_attempts ||= {})[entry] = invocation.start_attempt(entry)
          end
        end

        # RubyLLM may infer zero for some failures. Save whether usage was observed
        # before it normalizes the attempt, along with the delivery error.
        def fail_attempt(entry, error)
          if @foundation_attempts&.key?(entry)
            (@foundation_failures ||= {})[entry] = [ error, entry.usage_available? ]
          end
          super
        ensure
          @foundation_failures&.delete(entry)
        end

        # finish receives the entry, while only succeed sees the response identifiers.
        def succeed(result)
          @foundation_response = result.raw if @foundation_attempts.present? && result.respond_to?(:raw)
          super
        ensure
          @foundation_response = nil
        end

        private

        def finish(entry, ...)
          super.tap do
            attempt = @foundation_attempts&.delete(entry)
            if attempt
              record_attempt(attempt, entry)
            end
          end
        end

        def record_attempt(attempt, entry)
          error, observed_usage = @foundation_failures&.[](entry)
          response = error.response if error.respond_to?(:response)
          response ||= @foundation_response
          tokens = entry.succeeded? || observed_usage ? entry.tokens : RubyLLM::Tokens.new
          cost = attempt_cost(entry, tokens:, error:, response:) if entry.succeeded? || observed_usage
          ExecutionContext.invocation.observe(attempt, entry, error:, response:, tokens:, cost:, **provider_identifiers(response))
        end

        def attempt_cost(entry, tokens:, error:, response:)
          return tokens.reported_cost if tokens.reported_cost.present? || error.is_a?(Errors::UnpricedModelResponse)

          returned_model = response.env[RETURNED_MODEL_FOR_PRICING] if response.is_a?(Faraday::Response) && response.env
          return entry.cost.total if returned_model.nil?
          return unless returned_model.present? && tokens.input.is_a?(Integer) && tokens.output.is_a?(Integer)

          # The native tracker falls back to the requested model's price when
          # resolution fails. An explicitly supplied returned model must price
          # using its own catalog entry, or remain unknown.
          model = RubyLLM.models.find(returned_model, provider: entry.provider, config: @config)
          RubyLLM::Cost.new(tokens:, model:).total
        rescue RubyLLM::ModelNotFoundError
          nil
        end

        def provider_identifiers(response)
          return {} unless response.is_a?(Faraday::Response)

          request_id = response.headers["x-request-id"]
          response_id = response.body["id"] if response.body.is_a?(Hash)
          {
            provider_request_id: (request_id if request_id.is_a?(String) && /\Areq[_-][a-zA-Z0-9-]{1,100}\z/.match?(request_id)),
            provider_response_id: (response_id if response_id.is_a?(String) && /\A(?:resp_|chatcmpl-)[a-zA-Z0-9-]{1,100}\z/.match?(response_id))
          }
        end
      end

      class Events
        def instrument(name, payload)
          return unless block_given?

          case name
          when "judgment.ruby_llm"
            scope = ExecutionContext.current
            return yield unless scope

            scope.invoke(provider: payload.fetch(:provider), model: payload.fetch(:model)) do
              ExecutionContext.invocation.correlate!
              yield.tap do |result|
                ExecutionContext.invocation.record_output { result.to_h }
              end
            end
          when "chat.ruby_llm"
            ExecutionContext.invocation&.correlate!
            yield
          else
            yield
          end
        end
      end

      def self.install
        RubyLLM::Chat.prepend(ChatRounds)
        RubyLLM::Accounting::Usage::Tracker.prepend(Attempts)
        RubyLLM::OpenTelemetry.enable(content: false)
      end
    end
  end
end
