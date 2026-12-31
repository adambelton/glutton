module Ratings
  module QualityScoring
    class ScoreRatingQualities
      class InterpretQualityEvidence
        MINIMUM_SUPPORT = 0.80
        COMPETING_SUPPORT = 0.60

        def self.call(probabilities)
          preference = probabilities.slice("reinforces", "ruled_out", "exception")
          competing = preference.select { |_, value| value >= COMPETING_SUPPORT }
          return competing.keys.first if competing.one? && competing.values.first >= MINIMUM_SUPPORT
          return if competing.values.any? { |value| value >= MINIMUM_SUPPORT }

          %w[praises_execution criticises_execution].find do |name|
            probabilities.key?(name) && probabilities.fetch(name) >= MINIMUM_SUPPORT
          end
        end
      end
    end
  end
end
