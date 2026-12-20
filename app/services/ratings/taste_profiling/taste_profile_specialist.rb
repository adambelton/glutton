module Ratings
  module TasteProfiling
    class TasteProfileSpecialist < RubyLLM::Agent
      CONFIGURATION = JSON.parse(Rails.root.join("config/taste_profile_synthesis.json").read).freeze
      CONFIGURATION_VERSION = "1".freeze
      OPERATION = "synthesize_taste_profile".freeze

      def self.context
        RubyLLM.context { |config| config.faraday_adapter = Foundation::AI::OpenAIResponsesRequest::Adapter }
      end

      model CONFIGURATION.fetch("model"), provider: :openai, protocol: :responses
      thinking effort: CONFIGURATION.fetch("effort").to_sym
      max_output_tokens CONFIGURATION.fetch("max_output_tokens")
    end
  end
end
