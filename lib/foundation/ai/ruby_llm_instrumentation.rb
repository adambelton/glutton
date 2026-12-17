module Foundation
  module AI
    module RubyLLMInstrumentation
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
              error, observed_usage = @foundation_failures&.[](entry)
              ExecutionContext.invocation.observe(attempt, entry, error:, observed_usage:, raw_response: @foundation_response)
            end
          end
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
