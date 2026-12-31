require "test_helper"
require_relative "../../../support/rating_profile_fixture"
require_relative "../../../support/ratings_evidence_stub"

class Ratings::ScoreRatingQualitiesPersistenceTest < ActiveSupport::TestCase
  include RatingsEvidenceStub
  include RatingProfileFixture
  self.use_transactional_tests = false

  setup do
    @user = Identity::UserGuest.create!
    @film = Registry::Film.create!(title: "Film with journal and profile evidence")
    @quality = quality_categories(:tone).qualities.create!(name: "Dread")
    observed_film_quality(film: @film, quality: @quality)
  end

  teardown do
    @user&.destroy_with_activity!
    discard_quality_fixtures(@film.id)
    @film&.destroy!
    @quality&.destroy!
  end

  test "a failed profile judgment leaves earlier accepted scores current" do
    rating_film = Ratings::RatingFilm.create!(user: @user, film: @film)
    rating = rating_film.submit_rating!(value: Ratings::Rating::Values::BRILLIANT, notes: "The gradual build unsettled me.")
    journal_http = ratings_http do |questions:, **|
      refute Ratings::Rating.current_transaction.open?
      journal_response(questions)
    end
    previous = stub_const(Ratings::QualityScoring::ScoreRatingQualities::JournalEvidenceJudge, :VERSION, "1") do
      score_with(rating, journal_http)
    end
    prior_score = previous.rating_qualities.sole
    publish_rating_profile(rating, "The viewer values gradually building dread.")

    http = ratings_http do |state:, questions:, **|
      refute Ratings::Rating.current_transaction.open?
      raise Net::ReadTimeout if state.key?(:taste_profile)

      journal_response(questions)
    end
    assert_no_difference [ -> { rating.rating_quality_assessments.count }, -> { rating.rating_qualities.count } ] do
      assert_equal :timeout, assert_raises(Ratings::Errors::QualityAssessmentFailed) { score_with(rating, http) }.reason
    end
    assert_equal 2, http.requests.size

    assert_equal previous, rating.reload.current_rating_quality_set
    assert_equal 2, rating.rating_evidence_judgments.count
    assert_equal [ prior_score.id, prior_score.score_source, prior_score.score ],
      rating.rating_qualities.sole.values_at(:id, :score_source, :score)
    retry_http = ratings_http do |questions:, state:, **|
      assert state.key?(:taste_profile)
      journal_response(questions)
    end
    replacement = score_with(rating, retry_http)
    assert_equal 1, retry_http.requests.size
    assert_equal 2, rating.rating_quality_sets.count
    assert_equal replacement, rating.reload.current_rating_quality_set
  end

  test "a failed interpretation write leaves both batches reusable by the ordinary job" do
    rating = Ratings::RatingFilm.create!(user: @user, film: @film).submit_rating!(value: "brilliant", notes: "A slow burn.")
    publish_rating_profile(rating, "Slow films work.")
    http = ratings_http { |questions:, **| journal_response(questions) }
    connection = Ratings::Rating.connection
    begin
      connection.add_check_constraint(:rating_quality_assessments, "rating_id <> #{rating.id}", name: "reject_composition")
      assert_raises(ActiveRecord::StatementInvalid) do
        with_typesafe_http(http) { Ratings::AssessRatingQualitiesJob.perform_now(rating.id) }
      end
      assert_equal 2, rating.rating_evidence_judgments.count
      assert_empty rating.rating_quality_assessments
      assert_empty rating.rating_quality_sets
    ensure
      connection.remove_check_constraint(:rating_quality_assessments, name: "reject_composition", if_exists: true)
    end

    with_typesafe_http(http) { Ratings::AssessRatingQualitiesJob.perform_now(rating.id) }
    assert_equal 2, http.requests.size
    assert_equal 1, rating.rating_quality_sets.count
  end

  private

  def journal_response(questions)
    { "model" => "jev-1.14.0", "usage" => { "input_tokens" => 125, "output_tokens" => 5 },
      "answers" => questions.keys.index_with { { "type" => "noul", "noul" => 0.1 } } }
  end
end
