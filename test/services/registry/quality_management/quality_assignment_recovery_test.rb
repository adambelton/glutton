require "test_helper"
require_relative "../../../support/quality_assessment_sources"

class Registry::QualityAssignmentRecoveryTest < ActiveSupport::TestCase
  include QualityAssessmentSources
  self.use_transactional_tests = false

  Capability = Registry::QualityManagement::AssignInitialFilmQualities

  setup do
    @film = imported_assignment_film(tmdb_id: 8_000_612)
    @quality = assessment_quality(name: "Recovery example")
    @client = Client.new
  end

  teardown do
    discard_quality_fixtures(@film.id)
    @film.destroy!
    @quality.destroy!
  end

  test "a lost judgment insert can repeat inference but never publishes a partial result" do
    fail_insert(Registry::FilmQualityJudgment)
    assert_empty @film.film_quality_judgments
    assert_empty @film.film_quality_assessments
    assert_recovers(requests: 2)
  end

  test "selection can fail before writing and the next job reuses the committed judgment" do
    interrupted = Class.new(Capability::AssessInitialFilmQualities) do
      def call
        raise "interrupted selection"
      end
    end
    stub_const(Capability, :AssessInitialFilmQualities, interrupted) do
      assert_equal :unexpected_failure, execute_job.fetch(:warnings).sole.fetch(:reason)
    end
    judgment = @film.film_quality_judgments.sole
    assert_empty @film.film_quality_assessments
    assert_empty @film.film_quality_sets
    assert_recovers
    assert_equal judgment, @film.current_film_quality_set.film_quality_assessment.film_quality_judgment
  end

  test "selection write failure leaves a committed judgment for the next job" do
    fail_insert(Registry::FilmQualityAssessment)
    judgment = @film.film_quality_judgments.sole
    assert_empty @film.film_quality_assessments
    assert_recovers
    assert_equal judgment, @film.current_film_quality_set.film_quality_assessment.film_quality_judgment
  end

  test "member write failure leaves both committed stages and the next job publishes once" do
    fail_insert(Registry::FilmQuality)
    assessment = @film.film_quality_assessments.sole
    assert_recovers
    assert_equal assessment, @film.current_film_quality_set.film_quality_assessment
    assert_equal :assessment_failed, execute_job.fetch(:warnings).sole.fetch(:reason)
    assert_equal 1, @client.requests.size
  end

  test "selection version alone replaces the assessment after an interrupted acceptance" do
    fail_insert(Registry::FilmQualitySet)
    previous = @film.film_quality_assessments.sole
    stub_const(Capability::AssessInitialFilmQualities, :VERSION, "2") do
      stub_const(Capability::AssessInitialFilmQualities, :MINIMUM_SUPPORT, 0.7) do
        assert_equal [ @film.id ], execute_job.fetch(:assigned_film_ids)
      end
    end
    accepted = @film.reload.current_film_quality_set.film_quality_assessment
    assert_not_equal previous, accepted
    assert_equal "2", accepted.selection_policy_version
    assert_equal previous.film_quality_judgment_id, accepted.film_quality_judgment_id
    assert_equal 1, @client.requests.size
  end

  test "GoodJob deserializes the existing import payload and recovers a committed assessment" do
    job = Registry::AssignInitialFilmQualitiesJob
    previous = job.queue_adapter
    job.queue_adapter = GoodJob::Adapter.new(execution_mode: :external)
    fail_insert(Registry::FilmQuality)
    assessment = @film.film_quality_assessments.sole
    delivery = job.set(queue: :registry_assignment).perform_later(film_ids: [ @film.id ])
    queued = GoodJob::Job.find_by!(active_job_id: delivery.job_id)
    assert_equal [ @film.id ], queued.serialized_params.fetch("arguments").sole.fetch("film_ids")
    execution = assess_with(@client) do
      GoodJob::Job.where(id: queued.id).perform_with_lock(lock_id: SecureRandom.uuid, lock_strategy: :skiplocked)
    end
    assert_nil execution.unhandled_error
    assert_predicate queued.reload.finished_at, :present?
    assert_equal assessment, @film.reload.current_film_quality_set.film_quality_assessment
    assert_equal 1, @client.requests.size
  ensure
    job.queue_adapter = previous
    if queued.present?
      GoodJob::Execution.where(active_job_id: queued.active_job_id).delete_all
      queued.destroy!
    end
  end

  private

  def execute_job
    assess_with(@client) { Registry::AssignInitialFilmQualitiesJob.perform_now(film_ids: [ @film.id ]) }
  end

  def fail_insert(model)
    failure = -> { raise ActiveRecord::StatementInvalid, "injected failure" }
    model.set_callback(:create, :after, failure)
    assert_equal :unexpected_failure, execute_job.fetch(:warnings).sole.fetch(:reason)
    assert_equal 1, @client.requests.size
    assert_nil @film.reload.current_film_quality_set
    assert_empty @film.film_quality_sets
    assert_empty Registry::FilmQuality.where(film_id: @film.id)
  ensure
    model.skip_callback(:create, :after, failure)
  end

  def assert_recovers(requests: 1)
    assert_equal [ @film.id ], execute_job.fetch(:assigned_film_ids)
    assert_equal requests, @client.requests.size
    assert_equal [ @quality ], @film.reload.qualities
    assert_equal @film.film_quality_sets.sole, @film.current_film_quality_set
    assert_equal @film.film_quality_judgments.sole, @film.film_quality_assessments.sole.film_quality_judgment
  end
end
