module Ratings
  module TasteProfiling
    class TasteProfileSpecialist < RubyLLM::Agent
      CONFIGURATION_VERSION = "1".freeze
      OPERATION = "synthesize_taste_profile".freeze

      def self.context
        RubyLLM.context { |config| config.faraday_adapter = Foundation::AI::OpenAIResponsesRequest::Adapter }
      end

      model "gpt-6.1-terra", provider: :openai, protocol: :responses
      thinking effort: :low
      max_output_tokens 3_200
      provider_options truncation: :disabled, store: false
    end
  end
end
