module Ratings
  module QualityScoring
    class ScoreRatingQualities
      class JournalEvidenceJudge < RubyLLM::Judge
        VERSION = "2".freeze

        model "jev-1.14.0", provider: :typesafe, assume_model_exists: true

        def self.question_policy
          JSON.parse(File.read(File.join(__dir__, "journal_evidence_questions_v#{VERSION}.json"))).merge("version" => VERSION)
        end
      end
    end
  end
end
