require "test_helper"
require_relative "../../support/quality_assessment_sources"

class Registry::AssignInitialFilmQualitiesJobTest < ActiveSupport::TestCase
  include QualityAssessmentSources

  test "zero matches log a manual review warning and retain a completed assessment" do
    film = imported_assignment_film
    assessment_quality
    output = StringIO.new
    original_logger = Rails.logger
    Rails.logger = ActiveSupport::Logger.new(output)
    assess_with(Client.new(default_support: 0.1)) do
      Registry::AssignInitialFilmQualitiesJob.perform_now(film_id: film.id)
    end
    assert_includes output.string, I18n.t("registry.assignment.warnings.no_qualities", film_id: film.id)
    assert_equal "completed", film.film_quality_assessments.sole.output.fetch("status")
    assert_empty film.film_quality_sets
  ensure
    Rails.logger = original_logger
  end

  test "a competing assignment supersedes the job and explicit operator admission still rejects it" do
    film = imported_assignment_film
    quality = assessment_quality
    client = Client.new(before_answer: -> { observed_film_quality(film:, quality:) })
    assess_with(client) do
      Registry::AssignInitialFilmQualitiesJob.perform_now(film_id: film.id)
    end
    assert_predicate film.reload.current_film_quality_set.baseline_observed_at, :present?
    error = assert_raises(Registry::Errors::AssignmentFailed) { assign(film_id: film.id, client:) }
    assert_equal :already_assigned, error.reason
    assert_equal 1, client.requests.size
  end

  test "without qualities finds unassessed and zero-match films but excludes assigned films" do
    unassessed = imported_assignment_film(tmdb_id: 800001)
    zero = imported_assignment_film(tmdb_id: 800002)
    assigned = imported_assignment_film(tmdb_id: 800003)
    assessment_quality
    assign(film_id: zero.id, client: Client.new(default_support: 0.1))
    assign(film_id: assigned.id, client: Client.new)
    assert_equal [ unassessed.id, zero.id ].sort, Registry::Film.without_qualities.pluck(:id).sort
    assert_equal 1, assigned.film_qualities.count
  end
end
