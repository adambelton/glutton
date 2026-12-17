module Registry
  module QualityManagement
    class FilmQualityJudge < RubyLLM::Judge
      model "jev-1.14.0", provider: :typesafe, assume_model_exists: true

      CONFIGURATION_VERSION = "1".freeze

      def self.workload_settings(maximum_requests:, maximum_cost_usd:)
        settings = Foundation::AI::TypeSafeRequest::CONFIGURATION
        settings.slice("input_token_price_usd", "read_timeout_seconds", "request_timeout_seconds")
          .merge(settings.fetch("defaults"))
          .merge({ "maximum_requests" => maximum_requests, "maximum_cost_usd" => maximum_cost_usd&.to_f }.compact)
          .merge("model" => model.fetch(:model))
      end
    end
  end
end
