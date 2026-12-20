require "test_helper"
require_relative "../../../support/quality_assessment_sources"

class Registry::QualityAssignmentTraceTest < ActiveSupport::TestCase
  include QualityAssessmentSources
  self.use_transactional_tests = false

  Judge = Registry::QualityManagement::FilmQualityJudge
  Execution = Foundation::AI::Execution
  Attempt = Foundation::AI::ExecutionAttempt

  setup do
    @film = imported_assignment_film(tmdb_id: 8_000_341)
    @quality = assessment_quality(name: "Catalogue evidence sentinel")
    @previous_provider = OpenTelemetry.tracer_provider
    @previous_tracer = ActivityMonitoring.operation_tracer
    @exporter = OpenTelemetry::SDK::Trace::Export::InMemorySpanExporter.new
    @provider = OpenTelemetry::SDK::Trace::TracerProvider.new
    @provider.add_span_processor(OpenTelemetry::SDK::Trace::Export::SimpleSpanProcessor.new(@exporter))
    OpenTelemetry.tracer_provider = @provider
    ActivityMonitoring.operation_tracer = @provider.tracer(ActivityMonitoring::Scopes::OPERATIONS)
    @old_ids = executions.ids
  end

  teardown do
    ActivityMonitoring.operation_tracer = @previous_tracer
    OpenTelemetry.tracer_provider = @previous_provider
    @provider.shutdown
    executions.where.not(id: @old_ids).delete_all
    Registry::FilmQuality.where(film_id: @film.id).delete_all
    Registry::FilmQualityAssessment.where(film_id: @film.id).delete_all
    Registry::Film.where(id: @film.id).delete_all
    Registry::Quality.where(id: @quality.id).delete_all
  end

  test "normal assignment records one native judgment and keeps catalogue evidence in Registry" do
    assessment = assign(film_id: @film.id).fetch(:film_quality_assessment).reload
    execution = executions.find_by!(business_operation_id: assessment.output.fetch("business_operation_id"))
    attempt = execution.attempts.sole
    assert_equal [ nil, "succeeded", "assess_film_qualities", "1", "1" ],
      execution.values_at(:user_id, :status, :specialist_operation, :instruction_version, :configuration_version)
    assert_equal %w[typesafe jev-1.14.0 typesafe jev-1.14.0],
      execution.values_at(:requested_provider, :requested_model, :resolved_provider, :resolved_model)
    assert_equal [ "responded", 100, 10, "estimated" ], attempt.values_at(:delivery, :input_tokens, :output_tokens, :cost_source)
    assert_in_delta assessment.output.fetch("calculated_cost_usd"), attempt.cost_usd, 0.000000001
    assert_nil Foundation::AI::ExecutionContent.find_by(execution:)
    assert_equal [ @quality.id ], @film.reload.quality_ids
    assert_equal 1, assessment.output.fetch("call_count")
    assert_equal @quality.name, assessment.output.fetch("definitions").sole.fetch("name")

    spans = @exporter.finished_spans
    native = spans.select { |span| span.name.start_with?("judgment ") }.sole
    operation = spans.find { |span| span.name == "Registry::QualityManagement::AssignInitialFilmQualities#call" }
    assert_equal assessment.id, operation.attributes.fetch(ActivityMonitoring::Attributes::FILM_QUALITY_ASSESSMENT_ID)
    assert_equal operation.trace_id, native.trace_id
    assert_equal native.hex_trace_id, assessment.output.fetch("trace_id")
    assert_equal native.hex_trace_id, execution.trace_id
    assert_equal native.hex_span_id, execution.span_id
    assert_equal execution.id, native.attributes.fetch(ActivityMonitoring::Attributes::AI_EXECUTION_ID)
    assert_equal execution.business_operation_id, native.attributes.fetch(ActivityMonitoring::Attributes::AI_BUSINESS_OPERATION_ID)
    assert spans.all? { |span| ActivityMonitoring::Scopes::ALL.include?(span.instrumentation_scope.name) }
    refute_includes spans.map(&:attributes).inspect, @quality.name
    refute_includes spans.map(&:attributes).inspect, "synthetic-key"
  end

  test "an exporter failure cannot undo the assessment or its accounting" do
    @exporter.define_singleton_method(:export) { |*, **| OpenTelemetry::SDK::Trace::Export::FAILURE }
    assessment = assign(film_id: @film.id).fetch(:film_quality_assessment)
    assert_equal "completed", assessment.output.fetch("status")
    assert_equal [ @quality.id ], @film.reload.quality_ids
    execution = executions.find_by!(business_operation_id: assessment.output.fetch("business_operation_id"))
    assert_equal "succeeded", execution.status
    assert_equal "succeeded", execution.attempts.sole.status
  end

  test "a stale domain proposal leaves the completed technical execution intact" do
    client = Client.new(before_answer: -> { @quality.recategorise!(quality_category: quality_categories(:emotional_character)) })
    error = assert_raises(Registry::Errors::AssignmentFailed) { assign(film_id: @film.id, client:) }
    assert_equal :stale_inputs, error.reason
    assessment = @film.film_quality_assessments.sole
    assert_equal "completed", assessment.output.fetch("status")
    assert_empty @film.reload.film_qualities
    execution = executions.find_by!(business_operation_id: assessment.output.fetch("business_operation_id"))
    assert_equal "succeeded", execution.status
    assert_equal "succeeded", execution.attempts.sole.status
    operation = @exporter.finished_spans.select { |span| span.name == "Registry::QualityManagement::AssignInitialFilmQualities#call" }.sole
    assert_equal "superseded", operation.attributes.fetch(ActivityMonitoring::Attributes::OUTCOME)
    assert_equal OpenTelemetry::Trace::Status::UNSET, operation.status.code
    assert_equal execution.business_operation_id, operation.attributes.fetch(ActivityMonitoring::Attributes::AI_BUSINESS_OPERATION_ID)
  end

  test "a post-dispatch accounting failure leaves a pending attempt and the job does not resend" do
    callback = ->(*) { raise ActiveRecord::StatementInvalid, "synthetic accounting failure" }
    original = Attempt.instance_method(:observe!)
    Attempt.define_method(:observe!, callback)
    client = Client.new
    result = assess_with(client) { Registry::AssignInitialFilmQualitiesJob.perform_now(film_ids: [ @film.id ]) }
    assert_equal :unexpected_failure, result.fetch(:warnings).sole.fetch(:reason)
    assert_equal 1, client.requests.size
    assessment = @film.film_quality_assessments.sole
    assert_equal "failed", assessment.output.fetch("status")
    assert_empty @film.reload.film_qualities
    execution = executions.find_by!(business_operation_id: assessment.output.fetch("business_operation_id"))
    assert_equal "running", execution.status
    assert_equal "pending", execution.attempts.sole.status
  ensure
    Attempt.define_method(:observe!, original)
  end

  test "execution and attempt admission failures prevent provider dispatch" do
    [ Execution, Attempt ].each do |record_class|
      callback = ->(*) { raise ActiveRecord::StatementInvalid, "synthetic admission failure" }
      record_class.set_callback(:create, :before, callback)
      client = Client.new
      begin
        assert_raises(Foundation::Errors::ExecutionUnavailable) { assign(film_id: @film.id, client:) }
        assert_empty client.requests
        assert_empty @film.reload.film_qualities
      ensure
        record_class.skip_callback(:create, :before, callback)
      end
    end

    assessments = @film.film_quality_assessments.order(:id).to_a
    assert_equal [ 0, 0 ], assessments.map { |assessment| assessment.output.fetch("call_count") }
    assert_nil executions.find_by(business_operation_id: assessments.first.output.fetch("business_operation_id"))
    assert_empty executions.find_by!(business_operation_id: assessments.last.output.fetch("business_operation_id")).attempts
  end

  test "a preflight budget rejection persists no dispatch or attempt" do
    http = TmdbHttp::Connection.new(response: nil)
    error = assert_raises(Registry::Errors::AssignmentFailed) do
      with_assessment_http(http) do
        workload_settings = Registry::QualityManagement::AssessInitialFilmQualities::WORKLOAD_SETTINGS.merge("maximum_cost_usd" => 0.00001)
        Registry::QualityManagement::AssignInitialFilmQualities.call(film_id: @film.id, workload_settings:)
      end
    end
    assert_equal :budget_exceeded, error.reason
    assert_empty http.requests
    assessment = @film.film_quality_assessments.sole
    assert_empty assessment.input
    assert_equal 0, assessment.output.fetch("call_count")
    assert_equal "not_sent", assessment.output.fetch("calls").sole.fetch("status")
    execution = executions.find_by!(business_operation_id: assessment.output.fetch("business_operation_id"))
    assert_equal "rejected", execution.status
    assert_empty execution.attempts
  end

  private

  def executions
    Execution.where(specialist: Judge.name)
  end
end
