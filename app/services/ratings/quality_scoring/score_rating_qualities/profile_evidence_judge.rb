module Ratings
  module QualityScoring
    class ScoreRatingQualities
      class ProfileEvidenceJudge < RubyLLM::Judge
        VERSION = "1".freeze

        model "jev-1.14.0", provider: :typesafe, assume_model_exists: true

        def self.question_policy
          JSON.parse(File.read(File.join(__dir__, "profile_evidence_questions_v#{VERSION}.json"))).merge("version" => VERSION)
        end
      end
    end
  end
end
