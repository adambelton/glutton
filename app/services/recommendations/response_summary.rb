module Recommendations
  class ResponseSummary
    Summary = Data.define(:accepted, :rejected, :rating_counts)

    def self.call(user_id:, film_ratings:)
      responses = RecommendationFilm::Responses
      accepted = RecommendationFilm.arel_table[:response].eq(responses::ACCEPTED).to_sql
      counts = RecommendationFilm.where(user_id:, response: responses::ALL)
        .joins("LEFT JOIN (#{film_ratings.to_sql}) AS current_viewer_ratings " \
          "ON current_viewer_ratings.film_id = recommendation_films.film_id AND #{accepted}")
        .group(:response, "current_viewer_ratings.value").count
      accepted_ratings = counts.select { |(response, _), _| response == responses::ACCEPTED }.transform_keys(&:last)
      Summary.new(accepted: accepted_ratings.values.sum, rejected: counts.fetch([ responses::REJECTED, nil ], 0),
        rating_counts: accepted_ratings)
    end
  end
end
