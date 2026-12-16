require "test_helper"

class FlowQualityActivityTest < ActiveSupport::TestCase
  test "recent changes include a quality outside the highest-ranked qualities and compare against its previous score" do
    viewer = Identity::UserGuest.create!
    category = quality_categories(:tone)
    prominent = %w[Isolation Dread Suspense].map { |name| category.qualities.create!(name:) }
    changed = category.qualities.create!(name: "Dream logic")
    previous_rating = nil

    travel_to 1.minute.ago do
      rate(viewer, "Established preferences", prominent, "brilliant")
      previous_rating = rate(viewer, "Revisited film", [ changed ], "not_for_me")
    end
    new_rating = previous_rating.rating_film.revise_rating!(previous_rating_id: previous_rating.id, value: "pretty_good")
    Ratings::QualityScoring::ScoreRatingQualities.call(rating_id: new_rating.id)

    profile = Ratings::TasteProfiling::ViewTasteProfile.preview(user_id: viewer.id)
    assert_equal prominent.map(&:name), profile.fetch(:quality_rankings).fetch(:top).first(3).pluck(:name)
    feedback = Ratings::TasteProfiling::ReadRatingFeedback.call(user_id: viewer.id, since: 30.seconds.ago, rating_ids: [ new_rating.id ])
    refute feedback.key?(:quality_rankings)
    group = feedback.fetch(:quality_change_groups).sole
    assert_equal new_rating.id, group.fetch(:rating_id)
    assert_equal [ { quality_id: changed.id, name: changed.name, delta: 2, source: "rating" } ], group.fetch(:changes)
  end

  test "opposing changes to a quality remain visible under their separate ratings" do
    viewer = Identity::UserGuest.create!
    quality = quality_categories(:tone).qualities.create!(name: "Dread")
    liked = rate(viewer, "First film", [ quality ], "pretty_good")
    disliked = rate(viewer, "Second film", [ quality ], "not_for_me")
    rate(viewer, "Film outside the preview", [ quality ], "brilliant")

    feedback = Ratings::QualityScoring::FlowQualityActivity.call(user_id: viewer.id, since: 1.minute.ago, rating_ids: [ liked.id, disliked.id ])
    groups = feedback.fetch(:quality_change_groups)
    assert_equal [ disliked.id, liked.id ], groups.pluck(:rating_id)
    assert_equal [ [ "Dread", -1 ], [ "Dread", 1 ] ], groups.map { |group| group.fetch(:changes).sole.values_at(:name, :delta) }
  end

  test "evidence source takes precedence over score magnitude within each rating" do
    viewer = Identity::UserGuest.create!
    category = quality_categories(:tone)
    film = Registry::Film.create!(title: "One film")
    rating = Ratings::RatingFilm.create!(user: viewer, film:).submit_rating!(value: "brilliant")
    evidence = {
      "Overall" => [ "rating", "unexpressed", 5 ],
      "Inferred" => [ "glutton_profile", "implicitly_expressed", 4 ],
      "Journal" => [ "rating_journal", "explicitly_expressed", 1 ]
    }
    qualities = evidence.keys.map { |name| category.qualities.create!(name:) }
    assessment = Ratings::RatingQualityAssessment.create!(rating:, input: [], output: {
      notes: {}, calls: [], qualities: qualities.to_h { |quality| [ quality.id.to_s, { name: quality.name, match_rule: nil, not_sufficient: nil } ] },
      decisions: qualities.map { |quality| { quality_id: quality.id, determination: nil, supporting_rating_ids: [], result_ids: [] } }
    })
    qualities.each do |quality|
      score_source, classification, score = evidence.fetch(quality.name)
      Ratings::RatingQuality.create!(rating:, rating_quality_assessment: assessment, quality:, score_source:, classification:, score:)
    end

    feedback = Ratings::QualityScoring::FlowQualityActivity.call(user_id: viewer.id, since: 1.minute.ago, rating_ids: [ rating.id ])
    assert_equal [ "Journal", "Inferred", "Overall" ], feedback.fetch(:quality_change_groups).sole.fetch(:changes).pluck(:name)
  end

  private

  def rate(viewer, title, qualities, value)
    film = Registry::Film.create!(title:)
    qualities.each { |quality| Registry::FilmQuality.create!(film:, quality:) }
    rating = Ratings::RatingFilm.create!(user: viewer, film:).submit_rating!(value:)
    Ratings::QualityScoring::ScoreRatingQualities.call(rating_id: rating.id)
    rating
  end
end
