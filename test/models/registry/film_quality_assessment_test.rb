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
    assert_equal original_category_id, assessment.reload.output.fetch("definitions").sole.fetch("quality_category_id")
    assert_raises(ActiveRecord::DeleteRestrictionError) { @film.destroy! }
    assert_raises(ActiveRecord::ReadOnlyRecord) { assessment.touch }
    assert_raises(ActiveRecord::ReadOnlyRecord) { assessment.destroy! }
  end

  test "accepted links must match the assessment film and selected quality" do
    assessment = record_assessment
    other_film = imported_assignment_film(tmdb_id: 800002)
    other_quality = assessment_quality(name: "Other quality")
    [ { film: other_film, quality: @quality },
      { film: @film, quality: other_quality } ].each do |attributes|
      link = Registry::FilmQuality.new(**attributes, film_quality_assessment: assessment)
      assert_not link.valid?
      assert link.errors.of_kind?(:film_quality_assessment, :invalid)
    end
    @film.apply_initial_qualities!(assessment:, expected_head: nil, acceptance_version: "1")
    assert_equal assessment, @film.film_qualities.sole.film_quality_assessment
    link = @film.film_qualities.sole.reload
    assert_empty link.film_quality_assessment.output.fetch("evidence")
    assert_equal [ link.id ], assessment.film_qualities.ids
    assert_raises(ActiveRecord::DeleteRestrictionError) { @film.destroy! }
  end

  test "storage prevents dangling and cross-film assessment links and incomplete assessment records" do
    assessment = record_assessment
    other_film = imported_assignment_film(tmdb_id: 800002)
    set = @film.create_current_film_quality_set!(film: @film, baseline_observed_at: Time.current)
    [ { film_id: other_film.id, film_quality_assessment_id: assessment.id },
      { film_id: @film.id, film_quality_assessment_id: -1 } ].each do |identities|
      assert_raises(ActiveRecord::InvalidForeignKey) do
        Registry::FilmQuality.transaction(requires_new: true) do
          # Deliberate bypass verifies the same-film provenance storage contract.
          Registry::FilmQuality.insert_all!([ identities.merge(film_quality_set_id: set.id, quality_id: @quality.id) ])
        end
      end
    end
    assert_raises(ActiveRecord::StatementInvalid) do
      Registry::FilmQualityAssessment.transaction(requires_new: true) do
        Registry::FilmQualityAssessment.insert_all!([ { film_id: @film.id, output: {} } ])
      end
    end
    assert_raises(ActiveRecord::StatementInvalid) do
      Registry::FilmQualityAssessment.transaction(requires_new: true) do
        Registry::FilmQualityAssessment.insert_all!([ { film_id: @film.id, input: {}, output: assessment.output } ])
      end
    end
  end

  test "rejects malformed snapshot contents even when all required fields are present" do
    assessment = record_assessment
    snapshot = assessment.output

    assert_no_difference "Registry::FilmQualityAssessment.count" do
      malformed_fields = [
        { "selected_quality_ids" => [ @quality.id.to_s ] },
        { "selection_decisions" => [ nil ] },
        { "source" => [] },
        { "selection_decisions" => [] },
        { "evidence" => { @quality.id.to_s => "P1" } }
      ]
      malformed_fields.each do |invalid_fields|
        assert_raises(ActiveRecord::RecordInvalid) do
          Registry::FilmQualityAssessment.create!(film: @film, output: snapshot.merge(invalid_fields),
            film_quality_judgment: assessment.film_quality_judgment, selection_policy_version: "1")
        end
      end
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

  test "a historical failed assessment remains readable and cannot be applied" do
    legacy = Registry::FilmQualityAssessment.create!(film: @film, output: {
      "status" => "failed", "assessed_at" => Time.current.iso8601, "source" => @film.quality_source,
      "definitions" => [], "categories" => [], "question_policy" => { "version" => "1", "minimum_support" => 0.6 },
      "minimum_support" => 0.6, "model" => "legacy", "support" => {}, "evidence" => {},
      "selected_quality_ids" => [], "selection_decisions" => [], "usage_complete" => false,
      "input_tokens" => nil, "calculated_cost_usd" => nil, "call_count" => 1,
      "calls" => [ { "status" => "failed" } ], "error" => { "reason" => "timeout" }
    })
    assert_equal "timeout", legacy.reload.output.dig("error", "reason")
    assert_empty legacy.support
    assert_raises(Registry::Errors::AssignmentFailed) do
      @film.apply_initial_qualities!(assessment: legacy, expected_head: nil, acceptance_version: "1")
    end
    assert_empty @film.film_quality_sets
  end

  test "an uncompleted assessment cannot be recorded as a completed assessment" do
    assert_raises(ActiveRecord::RecordInvalid) { Registry::FilmQualityAssessment.create!(film: @film, output: {}) }
    assert_empty @film.film_quality_assessments
  end
end
