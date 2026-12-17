module Foundation
  module AI
    module Compatibility
      module SystemOneResponse
        MAX_TOKEN_COUNT = (2**63) - 1
        TOKEN_FIELDS = %w[input_tokens output_tokens].freeze
        NOUL = "noul".freeze
        CHOICE = "choice".freeze

        def self.parse(body)
          JSON.parse(body, object_class: ProviderRequest::UniqueJsonObject)
        end

        def self.usage(body)
          return unless body.is_a?(Hash)

          counts = body["usage"]
          return unless counts.is_a?(Hash) && TOKEN_FIELDS.all? { |key| valid_token_count?(counts[key]) }

          RubyLLM::Tokens.new(input: counts["input_tokens"], output: counts["output_tokens"])
        end

        # Native parsing detects missing answers. Validate every answer retained
        # in the raw body because typed projection can discard extra keys or types.
        def self.valid_answers?(body, questions:)
          answers = body["answers"]
          answers.is_a?(Hash) && answers.all? do |id, answer|
            question = questions[id]
            question && valid_answer?(answer, question)
          end
        end

        def self.valid_answer?(answer, question)
          type = question.fetch("type")
          return false unless answer.is_a?(Hash) && answer["type"] == type

          case type
          when NOUL
            probability?(answer[NOUL])
          when CHOICE
            options = question.fetch("criteria")
            probabilities = answer["probabilities"]
            options.key?(answer["choice"]) && probabilities.is_a?(Hash) &&
              probabilities.keys.sort == options.keys.sort && probabilities.values.all? { |value| probability?(value) }
          else
            false
          end
        end
        private_class_method :valid_answer?

        def self.valid_token_count?(count)
          count.is_a?(Integer) && count.between?(0, MAX_TOKEN_COUNT)
        end
        private_class_method :valid_token_count?

        def self.probability?(value)
          value.is_a?(Numeric) && value.finite? && value.between?(0, 1)
        end
        private_class_method :probability?
      end
    end
  end
end
