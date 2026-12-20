module Registry
  module QualityManagement
    class FilmQualityJudge < RubyLLM::Judge
      model Foundation::AI::TypeSafeRequest::JEV_1_14,
        provider: Foundation::AI::TypeSafeRequest::PROVIDER, assume_model_exists: true

      CONFIGURATION_VERSION = "1".freeze
      OPERATION = "assess_film_qualities".freeze
    end
  end
end
