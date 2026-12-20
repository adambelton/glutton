module Registry
  module QualityManagement
    class FilmQualityJudge < RubyLLM::Judge
      model Foundation::AI::TypeSafeRequest::JEV_1_14,
        provider: Foundation::AI::TypeSafeRequest::PROVIDER, assume_model_exists: true

      CONFIGURATION_VERSION = "1".freeze
      OPERATION = "assess_film_qualities".freeze

      WORKLOAD_SETTINGS = Foundation::AI::TypeSafeRequest::CONFIGURATION.then do |settings|
        settings.slice("input_token_price_usd", "read_timeout_seconds", "request_timeout_seconds")
          .merge(settings.fetch("defaults"))
          .merge("model" => model.fetch(:model)).freeze
      end
    end
  end
end
