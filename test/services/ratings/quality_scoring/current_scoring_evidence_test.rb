require "test_helper"
require_relative "../../../support/quality_assessment_sources"
require_relative "../../../support/rating_profile_fixture"

class CurrentScoringEvidenceTest < ActiveSupport::TestCase
  include QualityAssessmentSources
  include RatingProfileFixture
  Score = Ratings::QualityScoring::ScoreRatingQualities

  setup do
    @film = imported_assignment_film
    @dread, @body, @isolation = %w[Dread Body Isolation].map { |name| assessment_quality(name:) }
    [ @dread, @body ].each { |quality| observed_film_quality(film: @film, quality:) }
    @viewer = Identity::UserGuest.create!
    @rating = Ratings::RatingFilm.create!(user: @viewer, film: @film).submit_rating!(value: "brilliant", notes: "Ambiguous.")
    @revision = publish_rating_profile(@rating, "The viewer enjoys dread.")
    @client = QualityAssessmentSources::Client.new(default_support: 0.1)
  end

  test "Registry replacement resolves the new vocabulary and only missing Profile groups" do
    initial = score
    replace_membership
    assert_equal initial, @rating.reload.current_rating_quality_set
    replacement = score
    assert_equal 4, @client.requests.size
    assert_equal [ @isolation.id.to_s ], @client.requests.last.fetch(:state).fetch("qualities").keys
    assert_equal [ @dread.id, @body.id ], initial.rating_qualities.order(:quality_id).pluck(:quality_id)
    assert_equal [ @dread.id, @isolation.id ], replacement.rating_qualities.order(:quality_id).pluck(:quality_id)
    assert_equal 2, replacement.rating_quality_assessment.profile_judgments.count
    assert_equal replacement, score
    assert_equal 4, @client.requests.size
  end

  test "a changed definition under the same ID invalidates just the affected Profile group and the whole journal batch" do
    score
    definitions = @rating.rating_film.accepted_quality_definitions
    changed = definitions.merge(@body.id.to_s => definitions.fetch(@body.id.to_s).merge("match_rule" => "Changed definition"))
    batch = assess_with(@client) do
      Score::ObtainJournalJudgment.new(rating: @rating).call(qualities: changed, context: nil, operation_id: SecureRandom.uuid)
    end
    groups = assess_with(@client) do
      Score::ObtainProfileJudgments.new(rating: @rating, revision: @revision).call(qualities: changed, context: nil, operation_id: SecureRandom.uuid)
    end
    assert_equal 4, @client.requests.size
    assert_equal changed, batch.input.fetch("qualities")
    assert_equal [ @body.id.to_s ], @client.requests.last.fetch(:state).fetch("qualities").keys
    refute_equal groups.fetch(@body.id.to_s), groups.fetch(@dread.id.to_s)
  end

  test "a stale catalogue head blocks publication while keeping successful work" do
    replace = true
    @client = QualityAssessmentSources::Client.new(before_answer: lambda do
      if replace
        replace = false
        replace_membership
      end
    end)
    assert_equal :stale_inputs, assert_raises(Ratings::Errors::QualityAssessmentFailed) { score }.reason
    assert_nil @rating.reload.current_rating_quality_set
    assert_equal 1, @rating.rating_quality_assessments.count
    assert_equal 2, @rating.rating_quality_judgments.count
  end

  test "deletion during inference cannot leave private data" do
    @client = QualityAssessmentSources::Client.new(before_answer: -> { @viewer.destroy_with_activity! })
    assert_raises(ActiveRecord::RecordNotFound) { score }
    assert_empty Ratings::RatingQualityJudgment.where(rating_id: @rating.id)
    assert_empty Ratings::RatingQualityAssessment.where(rating_id: @rating.id)
  end

  test "wrong model and invalid probabilities cannot produce downstream artefacts" do
    invalid = QualityAssessmentSources::Client.new(default_support: 1.1)
    wrong_model = QualityAssessmentSources::Client.new
    def wrong_model.model
      "other-model"
    end
    [ invalid, wrong_model ].each do |client|
      @client = client
      assert_equal :invalid_response, assert_raises(Ratings::Errors::QualityAssessmentFailed) { score }.reason
      assert_empty @rating.rating_quality_judgments
      assert_empty @rating.rating_quality_assessments
      assert_empty @rating.rating_quality_sets
    end
  end

  private

  def score
    assess_with(@client) { Score.call(rating_id: @rating.id) }
  end

  def replace_membership
    proposal = assess_fixture_for(film: @film, client: QualityAssessmentSources::Client.new(support: { "quality_#{@body.id}" => 0.1 }))
    @film.accept_quality_set!(assessment: proposal, expected_head: @film.current_film_quality_set_id, acceptance_version: "1")
  end
end
