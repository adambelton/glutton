module AssessedRecommendationFilms
  def unlock_recommendations_for(user:)
    quality = quality_categories(:tone).qualities.create!(name: "Slow pace")
    5.times do |index|
      film = Registry::Film.create!(title: "Rated film #{index}")
      assess_recommendation_film(user:, film:, quality:)
    end
  end

  def assess_recommendation_film(user:, film:, quality:)
    observed_film_quality(film:, quality:)
    rating_film = Ratings::RatingFilm.create!(user:, film:)
    rating = rating_film.submit_rating!(value: Ratings::Rating::Values::BRILLIANT)
    Ratings::QualityScoring::ScoreRatingQualities.call(rating_id: rating.id)
    Recommendations::RecommendationFilm.new(user:, film:).suppress!
  end
end
