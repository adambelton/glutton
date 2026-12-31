module Ratings
  module RatingQualityScores
    VERSION = "1".freeze
    UNEXPRESSED = {
      Rating::Values::BRILLIANT => 2,
      Rating::Values::PRETTY_GOOD => 1,
      Rating::Values::NOT_FOR_ME => -1,
      Rating::Values::GARBAGE => -2
    }.freeze

    def self.for(rating_value:, direct:, inferred:)
      baseline = UNEXPRESSED.fetch(rating_value)
      sign = baseline <=> 0
      sources = RatingQuality::ScoreSources

      case direct
      when "reinforces" then [ sources::RATING_JOURNAL, 5 * sign ]
      when "exception" then [ sources::RATING_JOURNAL, -5 * sign ]
      when "ruled_out" then [ sources::RATING_JOURNAL, 0 ]
      when "praises_execution" then [ sources::RATING_JOURNAL, 3 ]
      when "criticises_execution" then [ sources::RATING_JOURNAL, 0 ]
      when nil
        case inferred
        when "reinforces" then [ sources::GLUTTON_PROFILE, 3 * sign ]
        when "exception", "ruled_out" then [ sources::GLUTTON_PROFILE, 0 ]
        when nil then [ sources::RATING, baseline ]
        else raise Errors::QualityApplicationUnavailable
        end
      else
        raise Errors::QualityApplicationUnavailable
      end
    end
  end
end
