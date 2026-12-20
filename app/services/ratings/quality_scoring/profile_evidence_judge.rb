module Ratings
  module QualityScoring
    class ProfileEvidenceJudge < RubyLLM::Judge
      model Foundation::AI::TypeSafeRequest::JEV_1_14,
        provider: Foundation::AI::TypeSafeRequest::PROVIDER, assume_model_exists: true

      CONFIGURATION_VERSION = "1".freeze
      OPERATION = "assess_profile_evidence".freeze
    end
  end
end
