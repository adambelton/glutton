module Foundation
  module AI
    module Compatibility
      module SystemOneResponse
        def self.valid?(judgment, questions:, model:)
          response = judgment.raw
          return false unless response.status.between?(200, 299) && judgment.model == model

          body = response.body
          answers = body["answers"]
          usage = body["usage"]
          answers.is_a?(Hash) && answers.keys.sort == questions.keys.sort &&
            answers.values.all? { |answer| valid_probability?(answer) } &&
            usage.is_a?(Hash) && usage.values_at("input_tokens", "output_tokens")
              .all? { |count| count.is_a?(Integer) && count >= 0 }
        end

        # RubyLLM 2.2.3 accounts for usage before returning the raw judgment.
        # The native response parser translates malformed answers itself. A bad
        # token value can still raise in native costing before it returns.
        def self.malformed_usage_error?(error)
          error.name == :zero? && error.backtrace_locations&.first&.absolute_path ==
            "#{Gem.loaded_specs.fetch("ruby_llm").full_gem_path}/lib/ruby_llm/cost.rb"
        end

        def self.failure_reason(error)
          case error
          when RubyLLM::ConfigurationError, RubyLLM::ModelNotFoundError then :configuration
          when RubyLLM::ConnectionError then error.timeout? ? :timeout : :transport
          when RubyLLM::RateLimitError then :rate_limited
          when NoMethodError then :invalid_response
          else
            status = error.response&.status
            return :invalid_response if status&.between?(200, 299)

            { 401 => :authentication, 403 => :authentication, 404 => :not_found, 413 => :too_large }.fetch(status, :http_error)
          end
        end

        def self.valid_probability?(answer)
          return false unless answer.is_a?(Hash) && answer["type"] == "noul"

          value = answer["noul"]
          value.is_a?(Numeric) && value.finite? && value.between?(0, 1)
        end
        private_class_method :valid_probability?
      end
    end
  end
end
