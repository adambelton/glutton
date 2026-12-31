module Ratings
  module QualityScoring
    class ScoreRatingQualities
      class InterpretQualityEvidence
        MINIMUM_SUPPORT = 0.80
        COMPETING_SUPPORT = 0.60
        PREFERENCE_QUESTIONS = {
          "reinforces" => RatingQualityAssessment::Determinations::REINFORCES,
          "ruled_out" => RatingQualityAssessment::Determinations::RULED_OUT,
          "exception" => RatingQualityAssessment::Determinations::EXCEPTION
        }.freeze
        EXECUTION_QUESTIONS = {
          "praises_execution" => RatingQualityAssessment::Determinations::PRAISES_EXECUTION,
          "criticises_execution" => RatingQualityAssessment::Determinations::CRITICISES_EXECUTION
        }.freeze

        def self.call(probabilities)
          preference = probabilities.slice(*PREFERENCE_QUESTIONS.keys)
          competing = preference.select { |_, value| value >= COMPETING_SUPPORT }
          return PREFERENCE_QUESTIONS.fetch(competing.keys.first) if competing.one? && competing.values.first >= MINIMUM_SUPPORT
          return if competing.values.any? { |value| value >= MINIMUM_SUPPORT }

          EXECUTION_QUESTIONS.each do |question, determination|
            return determination if probabilities.key?(question) && probabilities.fetch(question) >= MINIMUM_SUPPORT
          end
          nil
        end
      end
    end
  end
end
