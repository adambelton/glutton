require "test_helper"
require_relative "../../../support/ratings_evidence_stub"

class Ratings::ScoreRatingQualitiesPersistenceTest < ActiveSupport::TestCase
  include RatingsEvidenceStub
  self.use_transactional_tests = false

  setup do
    @user = Identity::UserGuest.create!
    @film = Registry::Film.create!(title: "Film with journal and profile evidence")
    @quality = quality_categories(:tone).qualities.create!(name: "Dread")
    @film_quality = Registry::FilmQuality.create!(film: @film, quality: @quality)
  end

  teardown do
    @user&.destroy_with_activity!
    @film_quality&.destroy!
    @film&.destroy!
    @quality&.destroy!
  end

  test "journal and failed profile executions commit while earlier accepted scores stay current" do
    rating_film = Ratings::RatingFilm.create!(user: @user, film: @film)
    rating = rating_film.submit_rating!(value: Ratings::Rating::Values::BRILLIANT, notes: "The gradual build unsettled me.")
    journal_http = ratings_http do |questions:, **|
      refute Ratings::Rating.current_transaction.open?
      journal_response(questions)
    end
    previous = stub_const(Ratings::QualityScoring::CheckJournalEvidence, :CURRENT_VERSION, "1") do
      score_with(rating, journal_http)
    end
    prior_score = previous.rating_qualities.sole
    publish_profile_for(rating)

    http = ratings_http do |state:, questions:, **|
      refute Ratings::Rating.current_transaction.open?
      raise Net::ReadTimeout if state.key?(:taste_profile)

      journal_response(questions)
    end
    assert_no_difference [ -> { rating.rating_quality_assessments.count }, -> { rating.rating_qualities.count } ] do
      assert_equal :timeout, assert_raises(Ratings::Errors::QualityAssessmentFailed) { score_with(rating, http) }.reason
    end
    assert_equal 2, http.requests.size

    # Read from a different database session to demonstrate committed visibility.
    user_id = @user.id
    prior_operation = previous.output.fetch("business_operation_id")
    Foundation::AI::Execution.with_connection do
      executions = Thread.new do
        Foundation::AI::Execution.where(user_id:).where.not(business_operation_id: prior_operation)
          .includes(:attempts).order(:started_at).to_a
      end.value
      assert_equal %w[assess_journal_evidence assess_profile_evidence], executions.map(&:specialist_operation)
      journal, profile = executions
      assert_equal journal.business_operation_id, profile.business_operation_id
      assert_equal %w[succeeded failed], executions.map(&:status)
      assert_nil journal.failure_kind
      assert_equal "timeout", profile.failure_kind

      assert_equal [ "succeeded", "responded", 125, 5, BigDecimal("0.00000525"), "estimated" ],
        journal.attempts.sole.values_at(:status, :delivery, :input_tokens, :output_tokens, :cost_usd, :cost_source)
      attempt = profile.attempts.sole
      assert_equal %w[failed unknown timeout], attempt.values_at(:status, :delivery, :failure_kind)
      assert_equal [ nil, nil, nil, nil ], attempt.values_at(:input_tokens, :output_tokens, :cost_usd, :cost_source)
    end

    assert_equal previous.id, rating.rating_quality_assessments.sole.id
    assert_equal [ prior_score.id, prior_score.score_source, prior_score.score ],
      rating.rating_qualities.sole.values_at(:id, :score_source, :score)
  end

  private

  def journal_response(questions)
    { "model" => "jev-1.14.0", "usage" => { "input_tokens" => 125, "output_tokens" => 5 },
      "answers" => questions.keys.index_with { { "type" => "noul", "noul" => 0.1 } } }
  end

  def publish_profile_for(rating)
    profile = Ratings::TasteProfile.create!(user: @user)
    synthesis = Ratings::TasteProfileSynthesis.create!(taste_profile: profile, input: [], output: {
      evidence: [ { rating_id: rating.id, film_id: @film.id, film_title: @film.title, film_release_date: nil, text: rating.notes } ],
      profile: "The viewer values gradually building dread.",
      synthesis: { provider: "synthetic", model: "synthetic", usage: { input: 0, output: 0 } },
      trace_id: nil
    })
    profile.publish_revision!(synthesis:)
  end
end
