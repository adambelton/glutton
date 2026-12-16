module Ratings
  module RatingQualityScores
    UNEXPRESSED = {
      Rating::Values::BRILLIANT => 2,
      Rating::Values::PRETTY_GOOD => 1,
      Rating::Values::NOT_FOR_ME => -1,
      Rating::Values::GARBAGE => -2
    }.freeze

    def self.film_reaction(rating_value)
      UNEXPRESSED.fetch(rating_value).positive? ? "liked" : "disliked"
    end

    def self.for(rating_value:, direct:, inferred:)
      baseline = UNEXPRESSED.fetch(rating_value)
      sign = baseline <=> 0
      classifications = RatingQuality::Classifications
      sources = RatingQuality::ScoreSources

      case direct
      when "reinforces" then [ sources::RATING_JOURNAL, 5 * sign, classifications::EXPLICITLY_EXPRESSED ]
      when "exception" then [ sources::RATING_JOURNAL, -5 * sign, classifications::EXPLICITLY_EXPRESSED ]
      when "ruled_out" then [ sources::RATING_JOURNAL, 0, classifications::EXPLICITLY_EXPRESSED ]
      when "praises_execution" then [ sources::RATING_JOURNAL, 3, classifications::IMPLICITLY_EXPRESSED ]
      when "criticises_execution" then [ sources::RATING_JOURNAL, 0, classifications::IMPLICITLY_EXPRESSED ]
      else
        return [ sources::GLUTTON_PROFILE, inferred == "reinforces" ? 3 * sign : 0, classifications::IMPLICITLY_EXPRESSED ] if inferred.present?

        [ sources::RATING, baseline, classifications::UNEXPRESSED ]
      end
    end
  end
end
