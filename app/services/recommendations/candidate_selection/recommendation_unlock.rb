module Recommendations
  module CandidateSelection
    class RecommendationUnlock
      def self.enough_ratings_submitted?(user:)
        ::Ratings::RatingFilm.rated_at_least?(user:, minimum: Eligibility::MINIMUM_ASSESSED_FILMS)
      end

      def self.unlocked?(user:)
        return true if RecommendationFilm.where(user:).eligible.exists?

        assessed_set_ids = ::Ratings::RatingQuality.current_rating_qualities_for_user(user_id: user.id)
          .distinct.limit(Eligibility::MINIMUM_ASSESSED_FILMS).pluck(:rating_quality_set_id)
        Eligibility.enough_assessed_films?(count: assessed_set_ids.size)
      end
    end
  end
end
