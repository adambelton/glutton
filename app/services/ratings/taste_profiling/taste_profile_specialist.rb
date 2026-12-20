module Ratings
  module TasteProfiling
    class TasteProfileSpecialist < RubyLLM::Agent
      CONFIGURATION_VERSION = "1".freeze
      OPERATION = "synthesize_taste_profile".freeze

      def self.context
        RubyLLM.context { |config| config.faraday_adapter = Foundation::AI::OpenAIResponsesRequest::Adapter }
      end

      settings = JSON.parse(Rails.root.join("config/taste_profile_synthesis.json").read)
      model settings.fetch("model"), provider: :openai, protocol: :responses
      thinking effort: settings.fetch("effort").to_sym
      max_output_tokens settings.fetch("max_output_tokens")
      provider_options truncation: :disabled, store: false
    end
  end
end
