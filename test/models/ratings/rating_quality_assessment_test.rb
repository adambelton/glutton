require "test_helper"
require_relative "../../support/ratings_evidence_stub"
require_relative "../../support/rating_profile_fixture"

class Ratings::RatingQualityAssessmentTest < ActiveSupport::TestCase
  include RatingsEvidenceStub
  include RatingProfileFixture

  setup do
    @film = Registry::Film.create!(title: "Evidence")
    @quality = quality_categories(:tone).qualities.create!(name: "Dread")
    observed_film_quality(film: @film, quality: @quality)
    @rating = submit
    @profile = publish_rating_profile(@rating, "Dread is compelling.")
    @set = score_with(@rating, ratings_http do |questions:, **|
      { "model" => "jev-1.14.0", "usage" => { "input_tokens" => 12, "output_tokens" => 3 },
        "answers" => questions.keys.index_with { { "type" => "noul", "noul" => 0.2 } } }
    end)
    @assessment = @set.rating_quality_assessment
  end

  test "negative evidence has complete origins and a baseline contribution" do
    assert_equal 3, @assessment.profile_origins.size
    assert_equal [ @assessment.profile_judgments.sole.id ], @assessment.profile_origins.values.uniq
    assert_equal({ @quality.id.to_s => nil }, @assessment.decisions.fetch("profile"))
    assert_equal [ "rating", nil ], @assessment.resolved_evidence_for(@quality.id.to_s)
    member = @set.rating_qualities.sole
    assert_equal "rating", member.score_source
    assert_equal @rating, member.rating
    assert_equal @assessment, member.rating_quality_assessment
    [ member, @set, @assessment, @assessment.journal_judgment, @assessment.profile_judgments.sole ].each do |record|
      assert_raises(ActiveRecord::ReadOnlyRecord) { record.destroy! }
    end
  end

  test "scoring uses the resolved source and rejects impossible combinations" do
    scores = Ratings::RatingQualityScores
    %w[brilliant pretty_good not_for_me garbage].zip([ 2, 1, -1, -2 ]).each do |rating_value, baseline|
      sign = baseline <=> 0
      assert_equal baseline, scores.for(rating_value:, score_source: "rating", determination: nil)
      assert_equal 5 * sign, scores.for(rating_value:, score_source: "rating_journal", determination: "reinforces")
      assert_equal -5 * sign, scores.for(rating_value:, score_source: "rating_journal", determination: "exception")
      assert_equal 3 * sign, scores.for(rating_value:, score_source: "glutton_profile", determination: "reinforces")
      assert_equal 3, scores.for(rating_value:, score_source: "rating_journal", determination: "praises_execution")
      %w[criticises_execution ruled_out].each do |determination|
        assert_equal 0, scores.for(rating_value:, score_source: "rating_journal", determination:)
      end
      %w[exception ruled_out].each do |determination|
        assert_equal 0, scores.for(rating_value:, score_source: "glutton_profile", determination:)
      end
    end
    [ [ "rating", "reinforces" ], [ "rating_journal", nil ], [ "glutton_profile", "praises_execution" ] ].each do |score_source, determination|
      assert_raises(Ratings::Errors::QualityApplicationUnavailable) { scores.for(rating_value: "brilliant", score_source:, determination:) }
    end
  end

  test "incomplete, invalid and foreign interpretation dependencies fail before recording" do
    foreign = submit
    foreign_revision = publish_rating_profile(foreign, @profile.profile)
    assert_invalid(profile_origins: @assessment.profile_origins.merge("extra" => @assessment.profile_judgments.sole.id))
    assert_invalid(profile_origins: @assessment.profile_origins.except(@assessment.profile_origins.keys.first))
    assert_invalid(profile_origins: @assessment.profile_origins.transform_values { @assessment.journal_judgment_id })
    assert_invalid(taste_profile_revision: foreign_revision)
    assert_invalid(rating: foreign)
    assert_invalid(decisions: { "journal" => {}, "profile" => {} })
    assert_invalid(decisions: @assessment.decisions.merge("profile" => { @quality.id.to_s => "unknown" }))

    batch = @assessment.profile_judgments.sole
    [ { taste_profile_revision: foreign_revision }, { rating_film: foreign.rating_film },
      { probabilities: {} }, { probabilities: batch.probabilities.transform_values { 1.1 } } ].each do |invalid|
      assert_raises(ActiveRecord::RecordInvalid) do
        Ratings::RatingEvidenceJudgment.create!(rating: @rating, rating_film: @rating.rating_film,
          kind: "profile", taste_profile_revision: @profile, model: batch.model, inference_policy_version: "1",
          input: batch.input, provenance: batch.provenance, probabilities: batch.probabilities, **invalid)
      end
    end
  end

  test "storage contract - a damaged committed probability cannot be reused or repaired by scoring" do
    batch = @assessment.profile_judgments.sole
    Ratings::Rating.connection.execute("UPDATE rating_evidence_judgments SET probabilities='{\"invalid\":1}' WHERE id=#{batch.id}")
    failure = assert_raises(Ratings::Errors::QualityAssessmentFailed) do
      score_with(@rating, ratings_http { flunk "Unexpected inference" })
    end
    assert_equal :invalid_response, failure.reason
    assert_equal @set, @rating.reload.current_rating_quality_set
    assert_equal 2, @rating.rating_evidence_judgments.count
  end

  test "storage rejects crossed authority, generated origins and rating lineage" do
    other = submit
    connection = Ratings::Rating.connection
    [
      "UPDATE ratings SET current_rating_quality_set_id=#{@set.id} WHERE id=#{other.id}",
      "UPDATE rating_quality_sets SET rating_id=#{other.id} WHERE id=#{@set.id}",
      "UPDATE rating_evidence_judgments SET rating_film_id=#{other.rating_film_id} WHERE rating_id=#{@rating.id}",
      "UPDATE rating_quality_assessments SET rating_id=#{other.id} WHERE id=#{@assessment.id}"
    ].each do |sql|
      assert_raises(ActiveRecord::InvalidForeignKey) do
        connection.transaction(requires_new: true) { connection.execute(sql) }
      end
    end
    assert_raises(ActiveRecord::NotNullViolation) do
      connection.transaction(requires_new: true) do
        connection.execute("UPDATE rating_qualities SET score_source=NULL WHERE rating_quality_set_id=#{@set.id}")
      end
    end
    assert_equal %w[created_at id quality_id rating_quality_set_id score score_source updated_at], Ratings::RatingQuality.column_names.sort
  end

  test "empty acceptance is distinct from a missing pointer and an unaccepted proposal" do
    film = Registry::Film.create!(title: "Empty set")
    film.create_current_film_quality_set!(film:, baseline_observed_at: Time.current)
    film.save!
    rating = Ratings::RatingFilm.create!(user: Identity::UserGuest.create!, film:).submit_rating!(value: "brilliant")
    assessment = Ratings::RatingQualityAssessment.create!(rating:, film_quality_set: film.current_film_quality_set,
      composition_policy_version: "1", definitions: {}, decisions: { "journal" => {}, "profile" => {} }, profile_origins: {})
    assert_nil rating.reload.current_rating_quality_set
    assert_nil Ratings::QualityScoring::ScoreRatingQualities.call(rating_id: rating.id)
    assert_empty assessment.rating_quality_sets
    accepted = rating.apply_quality_assessment!(assessment:, expected_head: nil, scoring_version: "1")
    assert_equal accepted, rating.reload.current_rating_quality_set
    assert_empty accepted.rating_qualities
    assert_empty Ratings::QualityScoring::RatingQualityChanges.for_rating(user_id: rating.rating_film.user_id, rating_id: rating.id)
  end

  private

  def submit
    Ratings::RatingFilm.create!(user: Identity::UserGuest.create!, film: @film)
      .submit_rating!(value: "brilliant", notes: "I remember this film.")
  end

  def assert_invalid(**invalid)
    assert_raises(ActiveRecord::RecordInvalid) do
      Ratings::RatingQualityAssessment.create!(rating: @rating, film_quality_set: @film.current_film_quality_set,
        journal_judgment: @assessment.journal_judgment, taste_profile_revision: @profile,
        composition_policy_version: "1", definitions: @assessment.definitions, decisions: @assessment.decisions,
        profile_origins: @assessment.profile_origins, **invalid)
    end
  end
end
