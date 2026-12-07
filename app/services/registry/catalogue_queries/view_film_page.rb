module Registry
  module CatalogueQueries
    class ViewFilmPage
      Page = Data.define(:film, :library_film, :rating, :scores, :qualities, :match_percentage)

      def self.call(film_id:, user_id:)
        film = Film.find(film_id)
        library_film = Library::LibraryFilm.find_or_initialize_by(user_id:, film_id: film.id)
        rating = Ratings::Rating.current_for_user(user_id).find_by(rating_films: { film_id: film.id })
        qualities = film.qualities.includes(:quality_category).order(:name, :id).to_a
        current_scores = Ratings::RatingQuality.current_rating_qualities_for_user(user_id:)
        quality_ids = qualities.map(&:id)
        match_percentage = Recommendations::CandidateSelection::CalculateRecommendationMatch.call(quality_ids:,
          rating_scores: current_scores.where(quality_id: quality_ids).pluck(:rating_id, :quality_id, :score))
        watched = library_film.watched?
        scores = if watched && rating.present?
          current_scores.where(rating_id: rating.id).joins(:quality).includes(quality: :quality_category).order("qualities.name", :id).to_a
        else
          []
        end
        Page.new(film:, library_film:, rating:, scores:, qualities: (watched ? qualities : []), match_percentage:)
      end
    end
  end
end
