module Ratings
  module QualityScoring
    class CountPreferenceEvidence
      def self.call(user_id:)
        counts = RatingQuality.current_rating_qualities_for_user(user_id:).group(:score_source).count
        RatingQuality::ScoreSources::ALL.index_with { |source| counts.fetch(source, 0) }
      end
    end
  end
end
