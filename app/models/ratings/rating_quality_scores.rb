module Ratings
  module RatingQualityScores
    VERSION = "1".freeze
    BASELINE_SCORES = {
      Rating::Values::BRILLIANT => 2,
      Rating::Values::PRETTY_GOOD => 1,
      Rating::Values::NOT_FOR_ME => -1,
      Rating::Values::GARBAGE => -2
    }.freeze

    def self.for(rating_value:, score_source:, determination:)
      baseline = BASELINE_SCORES.fetch(rating_value)
      sign = baseline <=> 0
      sources = RatingQuality::ScoreSources
      decisions = RatingQualityAssessment::Determinations

      case score_source
      when sources::RATING
        return baseline if determination.nil?
      when sources::RATING_JOURNAL
        case determination
        when decisions::REINFORCES then return 5 * sign
        when decisions::EXCEPTION then return -5 * sign
        when decisions::PRAISES_EXECUTION then return 3
        when decisions::RULED_OUT, decisions::CRITICISES_EXECUTION then return 0
        end
      when sources::GLUTTON_PROFILE
        case determination
        when decisions::REINFORCES then return 3 * sign
        when decisions::EXCEPTION, decisions::RULED_OUT then return 0
        end
      end
      raise Errors::QualityApplicationUnavailable
    end
  end
end
