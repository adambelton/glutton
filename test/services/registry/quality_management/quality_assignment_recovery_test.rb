require "test_helper"
require_relative "../../../support/quality_assessment_sources"

class Registry::QualityAssignmentRecoveryTest < ActiveSupport::TestCase
  include QualityAssessmentSources
  self.use_transactional_tests = false

  Capability = Registry::QualityManagement::AssignInitialFilmQualities

  Job = Registry::AssignInitialFilmQualitiesJob

  setup do
    @previous_adapter = Job.queue_adapter
    Job.queue_adapter = GoodJob::Adapter.new(execution_mode: :external)
    @jobs = []
    @film = imported_assignment_film(tmdb_id: 8_000_612)
    @quality = assessment_quality(name: "Recovery example")
    @client = Client.new
  end

  teardown do
    Job.queue_adapter = @previous_adapter
    @jobs.each do |job|
      GoodJob::Execution.where(active_job_id: job.active_job_id).delete_all
      job.destroy!
    end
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
      assert_equal "interrupted selection", failed_execution.message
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
    assert_nil execute_job.unhandled_error
    assert_equal 1, @client.requests.size
  end

  test "selection version alone replaces the assessment after an interrupted acceptance" do
    fail_insert(Registry::FilmQualitySet)
    previous = @film.film_quality_assessments.sole
    stub_const(Capability::AssessInitialFilmQualities, :VERSION, "2") do
      stub_const(Capability::AssessInitialFilmQualities, :MINIMUM_SUPPORT, 0.7) do
        assert_nil retry_assignment.unhandled_error
      end
    end
    accepted = @film.reload.current_film_quality_set.film_quality_assessment
    assert_not_equal previous, accepted
    assert_equal "2", accepted.selection_policy_version
    assert_equal previous.film_quality_judgment_id, accepted.film_quality_judgment_id
    assert_equal 1, @client.requests.size
  end

  test "GoodJob records an individual provider failure without confidential text or failed artefacts" do
    @client = Client.new(before_answer: -> { raise "private-test-key private-provider-response" })
    failure = failed_execution
    assert_equal :unexpected_failure, failure.reason
    assert_nil failure.cause
    refute_includes @jobs.sole.error, "private-"
    assert_empty @film.film_quality_judgments
    assert_empty @film.film_quality_assessments
    assert_empty @film.film_quality_sets
  end

  test "invalid probability fails the job and a new valid response can succeed on retry" do
    @client = Client.new(default_support: 1.01)
    assert_equal :invalid_response, failed_execution.reason
    assert_equal 1, @client.requests.size
    assert_empty @film.film_quality_judgments
    assert_empty @film.film_quality_assessments
    assert_empty @film.film_quality_sets
    @client = Client.new
    assert_recovers
  end

  test "zero matches finish successfully without publishing" do
    @client = Client.new(default_support: 0.1)
    assert_nil execute_job.unhandled_error
    assert_empty @film.film_quality_assessments.sole.output.fetch("selected_quality_ids")
    assert_empty @film.film_quality_sets
    assert_equal 1, @client.requests.size
  end

  test "stale vocabulary supersedes the job without a technical failure" do
    @client = Client.new(before_answer: -> { @quality.recategorise!(quality_category: quality_categories(:emotional_character)) })
    assert_nil execute_job.unhandled_error
    assert_equal 1, @film.film_quality_assessments.count
    assert_empty @film.film_quality_sets
  end

  private

  def execute_job
    delivery = Job.set(queue: :registry_assignment).perform_later(film_id: @film.id)
    queued = GoodJob::Job.find_by!(active_job_id: delivery.job_id)
    @jobs << queued
    assert_equal @film.id, queued.serialized_params.fetch("arguments").sole.fetch("film_id")
    perform_queued(queued)
  end

  def retry_assignment
    queued = @jobs.sole
    queued.retry_job
    perform_queued(queued)
  end

  def perform_queued(queued)
    execution = assess_with(@client) do
      GoodJob::Job.where(id: queued.id).perform_with_lock(lock_id: SecureRandom.uuid, lock_strategy: :skiplocked)
    end
    assert_predicate queued.reload, :finished?
    assert_equal execution.unhandled_error.present?, queued.error.present?
    execution
  end

  def failed_execution
    error = execute_job.unhandled_error
    assert_predicate error, :present?
    error
  end

  def fail_insert(model)
    failure = -> { raise ActiveRecord::StatementInvalid, "injected failure" }
    model.set_callback(:create, :after, failure)
    assert_equal "injected failure", failed_execution.message
    assert_equal 1, @client.requests.size
    assert_nil @film.reload.current_film_quality_set
    assert_empty @film.film_quality_sets
    assert_empty Registry::FilmQuality.where(film_id: @film.id)
  ensure
    model.skip_callback(:create, :after, failure)
  end

  def assert_recovers(requests: 1)
    assert_nil retry_assignment.unhandled_error
    assert_equal requests, @client.requests.size
    assert_equal [ @quality ], @film.reload.qualities
    assert_equal @film.film_quality_sets.sole, @film.current_film_quality_set
    assert_equal @film.film_quality_judgments.sole, @film.film_quality_assessments.sole.film_quality_judgment
  end
end
