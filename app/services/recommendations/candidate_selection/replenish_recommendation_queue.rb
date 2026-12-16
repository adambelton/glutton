module Recommendations
  module CandidateSelection
    class ReplenishRecommendationQueue
      Result = Data.define(:recommendation_film, :assessed_film_count, :minimum_assessed_films, :match_percentage) do
        def unlocked?
          recommendation_film.present? || assessed_film_count >= minimum_assessed_films
        end
      end

      def self.call(user_id:, excluding_film_id: nil)
        RecommendationFilm.transaction(requires_new: true) do
          user = Identity::User.lock.find_by(id: user_id)
          raise Identity::Errors::Unavailable unless user&.active?

          queue = RecommendationFilm.where(user:).eligible
          queue = queue.where.not(film_id: excluding_film_id) if excluding_film_id.present?
          recommendation_film = queue.in_queue_order.includes(:film).first
          minimum = Eligibility::MINIMUM_ASSESSED_FILMS
          if recommendation_film.present?
            quality_ids = recommendation_film.film.quality_ids
            calculation = CalculateRecommendationMatch.for_user(user_id:, quality_ids:)
            match_percentage = calculation.candidate(film_id: recommendation_film.film_id, quality_ids:).match_percentage
            next Result.new(recommendation_film:, assessed_film_count: nil, minimum_assessed_films: minimum, match_percentage:)
          end

          ranking = FindRecommendationCandidates.call(user:, excluding_film_id:)
          if ranking.film.present?
            recommendation_film = RecommendationFilm.create!(user:, film: ranking.film, recommended_at: Time.current)
          end

          Result.new(recommendation_film:, assessed_film_count: ranking.assessed_film_count, minimum_assessed_films: minimum,
            match_percentage: ranking.match_percentage)
        end
      end
    end
  end
end
