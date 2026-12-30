require "test_helper"
require_relative "../../support/quality_assessment_sources"

class Registry::FilmQualityAssessmentTest < ActiveSupport::TestCase
  include QualityAssessmentSources

  setup do
    @film = imported_assignment_film
    @quality = assessment_quality
  end

  def record_assessment
    assess_fixture_for(film: @film)
  end

  test "recording is separate from application and retained evidence survives vocabulary edits" do
    assessment = record_assessment
    assert_empty @film.reload.film_qualities
    original_category_id = @quality.quality_category_id
    @quality.recategorise!(quality_category: quality_categories(:emotional_character))
    assert_equal original_category_id, assessment.reload.output.fetch("selection_decisions").sole.fetch("quality_category_id")
    assert_raises(ActiveRecord::DeleteRestrictionError) { @film.destroy! }
    assert_raises(ActiveRecord::ReadOnlyRecord) { assessment.touch }
    assert_raises(ActiveRecord::ReadOnlyRecord) { assessment.destroy! }
  end

  test "members derive their film and assessment from the generated set" do
    assessment = record_assessment
    set = @film.apply_initial_qualities!(assessment:, expected_head: nil, acceptance_version: "1")
    link = set.film_qualities.sole.reload
    assert_equal @film, link.film
    assert_equal assessment, link.film_quality_assessment
    assert_equal [ link ], assessment.film_qualities
    assert_raises(ActiveRecord::ReadOnlyRecord) { link.destroy! }
  end

  test "a selection requires a judgment and complete decisions" do
    assessment = record_assessment
    assert_raises(ActiveRecord::RecordInvalid) do
      Registry::FilmQualityAssessment.create!(film: @film, selection_policy_version: "1", output: assessment.output)
    end
    assert_raises(ActiveRecord::RecordInvalid) do
      Registry::FilmQualityAssessment.create!(film: @film, film_quality_judgment: assessment.film_quality_judgment,
        selection_policy_version: "1", output: assessment.output.merge("selection_decisions" => []))
    end
    assert_raises(ActiveRecord::NotNullViolation) do
      Registry::FilmQualityAssessment.transaction(requires_new: true) do
        Registry::FilmQualityAssessment.insert_all!([ { film_id: @film.id, selection_policy_version: "1", output: assessment.output } ])
      end
    end
  end

  test "a misspelled selection reason cannot turn an accepted quality into an omission" do
    assessment = record_assessment
    assert_equal [ @quality.id ], assessment.selected_quality_ids
    decision = assessment.output.fetch("selection_decisions").sole.merge("reason" => "selcted")

    assert_no_difference("Registry::FilmQualityAssessment.count") do
      assert_raises(ActiveRecord::RecordInvalid) do
        Registry::FilmQualityAssessment.create!(film: @film, film_quality_judgment: assessment.film_quality_judgment,
          selection_policy_version: "1", output: assessment.output.merge("selection_decisions" => [ decision ]))
      end
    end
  end

  test "selection decisions require integer identities, a positive integer rank and a reason" do
    assessment = record_assessment
    decision = assessment.output.fetch("selection_decisions").sole
    [ nil, decision.except("reason"), decision.merge("quality_id" => @quality.id.to_s),
      decision.merge("quality_category_id" => nil), decision.merge("rank" => 0),
      decision.merge("rank" => 1.5) ].each do |malformed|
      candidate = Registry::FilmQualityAssessment.new(film: @film, film_quality_judgment: assessment.film_quality_judgment,
        selection_policy_version: "1", output: assessment.output.merge("selection_decisions" => [ malformed ]))
      refute candidate.valid?
      assert candidate.errors.of_kind?(:output, :invalid)
    end
  end

  test "a removed selected quality prevents application instead of silently omitting it" do
    assessment = record_assessment
    @quality.destroy!
    error = assert_raises(Registry::Errors::AssignmentFailed) do
      @film.apply_initial_qualities!(assessment:, expected_head: nil, acceptance_version: "1")
    end
    assert_equal :stale_inputs, error.reason
    assert_empty @film.reload.film_qualities
  end

  test "an uncompleted assessment cannot be recorded as a completed assessment" do
    assert_raises(ActiveRecord::RecordInvalid) { Registry::FilmQualityAssessment.create!(film: @film, output: {}) }
    assert_empty @film.film_quality_assessments
  end
end
