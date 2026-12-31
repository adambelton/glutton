module RatingProfileFixture
  def publish_rating_profile(rating, text)
    lineage = rating.rating_film
    profile = Ratings::TasteProfile.find_or_create_by!(user: lineage.user)
    synthesis = Ratings::TasteProfileSynthesis.create!(taste_profile: profile, input: [], output: {
      evidence: [ { rating_id: rating.id, film_id: lineage.film_id, film_title: lineage.film.title,
        film_release_date: nil, text: rating.notes } ],
      profile: text, synthesis: { provider: "synthetic", model: "synthetic", usage: { input: 0, output: 0 } },
      trace_id: nil
    })
    profile.publish_revision!(synthesis:)
  end
end
