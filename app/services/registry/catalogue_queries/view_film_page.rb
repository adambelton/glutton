module Registry
  module CatalogueQueries
    class ViewFilmPage
      Page = Data.define(:film, :library_film, :rating, :scores, :qualities, :match_percentage, :show_qualities)

      def self.call(film_id:, user:)
        user_id = user.id
        film = Film.find(film_id)
        library_film = Library::LibraryFilm.find_or_initialize_by(user_id:, film_id: film.id)
        rating = Ratings::Rating.current_for_user(user_id).find_by(rating_films: { film_id: film.id })
        qualities = film.qualities.includes(:quality_category).order(:name, :id).to_a
        current_scores = Ratings::RatingQuality.current_rating_qualities_for_user(user_id:)
        quality_ids = qualities.map(&:id)
        calculation = Recommendations::CandidateSelection::CalculateRecommendationMatch.for_user(user_id:, quality_ids:)
        match_percentage = calculation.candidate(film_id: film.id, quality_ids:).match_percentage
        watched = library_film.watched?
        scores = if watched && rating.present?
          current_scores.where(rating_quality_set_id: rating.current_rating_quality_set_id).joins(:quality).includes(quality: :quality_category).order("qualities.name", :id).to_a
        else
          []
        end
        show_qualities = watched || user.superuser?
        Page.new(film:, library_film:, rating:, scores:, qualities: (show_qualities ? qualities : []), match_percentage:,
          show_qualities:)
      end
    end
  end
end
