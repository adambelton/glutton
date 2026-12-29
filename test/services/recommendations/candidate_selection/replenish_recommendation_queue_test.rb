require "test_helper"
require_relative "../../../support/quality_assessment_sources"
require_relative "../../../support/assessed_recommendation_films"

class Recommendations::ReplenishRecommendationQueueTest < ActiveSupport::TestCase
  include AssessedRecommendationFilms
  include QualityAssessmentSources

  test "records from suppression alone do not skip ranking and the exclusion applies to admission" do
    user = Identity::UserGuest.create!
    first = Registry::Film.create!(title: "First ranked")
    second = Registry::Film.create!(title: "Second ranked")
    suppression_only = Recommendations::RecommendationFilm.new(user:, film: second)
    suppression_only.suppress!

    assert_no_difference "Recommendations::RecommendationFilm.count" do
      result = Recommendations::CandidateSelection::ReplenishRecommendationQueue.call(user_id: user.id)
      assert_not result.unlocked?
      assert_nil result.recommendation_film
    end

    unlock_recommendations_for(user:)
    result = Recommendations::CandidateSelection::ReplenishRecommendationQueue.call(user_id: user.id)
    assert_equal first.id, result.recommendation_film.film_id
    assert_predicate result.recommendation_film.recommended_at, :present?
    assert_nil suppression_only.reload.recommended_at

    assert_equal :processed, suppression_only.discard_suppression_only_record!
    assert_not Recommendations::RecommendationFilm.exists?(suppression_only.id)

    assert_difference "Recommendations::RecommendationFilm.count", 1 do
      result = Recommendations::CandidateSelection::ReplenishRecommendationQueue.call(user_id: user.id, excluding_film_id: first.id)
      assert_equal second.id, result.recommendation_film.film_id
      assert_predicate result.recommendation_film.recommended_at, :present?
    end
  end

  test "match follows current quality averages while an admitted film stays in the queue" do
    user = Identity::UserGuest.create!
    category = Registry::QualityCategory.create!(name: "Match", maximum_qualities: 5)
    qualities = 5.times.map { |index| assessment_quality(name: "Match quality #{index}", category:) }
    candidate = imported_assignment_film
    qualities.each { |quality| observed_film_quality(film: candidate, quality:) }
    ratings = 8.times.map do |index|
      film = Registry::Film.create!(title: "Source film #{index}")
      qualities.each { |quality| observed_film_quality(film:, quality:) }
      rating = Ratings::RatingFilm.create!(user:, film:).submit_rating!(value: "brilliant")
      Ratings::QualityScoring::ScoreRatingQualities.call(rating_id: rating.id)
      Recommendations::RecommendationFilm.new(user:, film:).suppress!
      rating
    end

    result = Recommendations::CandidateSelection::ReplenishRecommendationQueue.call(user_id: user.id)
    assert_equal candidate, result.recommendation_film.film
    assert_equal 83, result.match_percentage

    unknown = assessment_quality(name: "Unscored quality", category:)
    observed_film_quality(film: candidate, quality: unknown)
    assert_equal 78, Recommendations::CandidateSelection::ReplenishRecommendationQueue.call(user_id: user.id).match_percentage
    # A complete replacement excludes the unscored trait. Its old link stays in history.
    baseline = candidate.current_film_quality_set
    proposal = assess_fixture_for(film: candidate, client: Client.new(support: { "quality_#{unknown.id}" => 0.1 }))
    candidate.accept_quality_set!(assessment: proposal, expected_head: baseline.id, acceptance_version: "1")
    assert_includes baseline.qualities, unknown

    ratings.first(5).each_with_index do |rating, index|
      revised = rating.rating_film.revise_rating!(previous_rating_id: rating.id, value: "garbage")
      Ratings::QualityScoring::ScoreRatingQualities.call(rating_id: revised.id)
      expected_match = [ 75, 67, 58, 50, 42 ].fetch(index)
      queued = Recommendations::CandidateSelection::ReplenishRecommendationQueue.call(user_id: user.id)
      assert_equal result.recommendation_film, queued.recommendation_film
      assert_equal expected_match, queued.match_percentage

      assert_no_difference "Recommendations::RecommendationFilm.count" do
        preview = Recommendations::CandidateSelection::FindRecommendationCandidates.preview(user:, limit: 1)
        assert_equal candidate, preview.matches.sole.film
        assert_equal queued.match_percentage, preview.matches.sole.match_percentage
      end
    end
  end
end
