require "test_helper"
require_relative "../../../support/quality_assessment_sources"

class Registry::QualityAssignmentTraceTest < ActiveSupport::TestCase
  include QualityAssessmentSources
  self.use_transactional_tests = false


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
  end

  teardown do
    ActivityMonitoring.operation_tracer = @previous_tracer
    OpenTelemetry.tracer_provider = @previous_provider
    @provider.shutdown
    discard_quality_fixtures(@film.id)
    Registry::Film.where(id: @film.id).delete_all
    Registry::Quality.where(id: @quality.id).delete_all
  end

  test "normal assignment records one native judgment and keeps catalogue evidence in Registry" do
    assessment = assign(film_id: @film.id).fetch(:film_quality_assessment).reload
    assert_equal 100, assessment.film_quality_judgment.provenance.fetch("input_tokens")
    assert_in_delta 0.0000042, assessment.film_quality_judgment.provenance.fetch("calculated_cost_usd"), 0.000000001
    assert_equal [ @quality.id ], @film.reload.quality_ids
    assert_equal 1, @film.film_quality_judgments.count
    assert_equal @quality.name, assessment.output.fetch("definitions").sole.fetch("name")

    spans = @exporter.finished_spans
    native = spans.select { |span| span.name.start_with?("judgment ") }.sole
    operation = spans.find { |span| span.name == "Registry::QualityManagement::AssignInitialFilmQualities#call" }
    assert_equal assessment.id, operation.attributes.fetch(ActivityMonitoring::Attributes::FILM_QUALITY_ASSESSMENT_ID)
    assert_equal operation.trace_id, native.trace_id
    assert_equal native.hex_trace_id, assessment.film_quality_judgment.provenance.fetch("trace_id")
    assert_equal operation.span_id, native.parent_span_id
    assert_equal [ 100, 10 ], native.attributes.values_at("gen_ai.usage.input_tokens", "gen_ai.usage.output_tokens")
    assert_equal assessment.film_quality_judgment.provenance.fetch("business_operation_id"), operation.attributes.fetch(ActivityMonitoring::Attributes::AI_BUSINESS_OPERATION_ID)
    assert spans.all? { |span| ActivityMonitoring::Scopes::ALL.include?(span.instrumentation_scope.name) }
    refute_includes spans.map(&:attributes).inspect, @quality.name
    refute_includes spans.map(&:attributes).inspect, "synthetic-key"
  end

  test "reusing zero matches adds a business operation without another native usage span" do
    client = Client.new(default_support: 0.1)
    2.times { assign(film_id: @film.id, client:) }
    spans = @exporter.finished_spans
    assert_equal 2, spans.count { |span| span.name == "Registry::QualityManagement::AssignInitialFilmQualities#call" }
    assert_equal 1, spans.count { |span| span.name.start_with?("judgment ") }
    assert_equal 1, client.requests.size
    refute_includes spans.map(&:attributes).inspect, @quality.name
  end

  test "technical failure records the operation without a fabricated assessment or provider content" do
    client = Client.new(before_answer: -> { raise Net::ReadTimeout.new("private-response") })
    error = assert_raises(Registry::Errors::AssignmentFailed) { assign(film_id: @film.id, client:) }
    assert_equal :timeout, error.reason
    spans = @exporter.finished_spans
    operation = spans.select { |span| span.name == "Registry::QualityManagement::AssignInitialFilmQualities#call" }.sole
    assert_equal OpenTelemetry::Trace::Status::ERROR, operation.status.code
    assert_predicate operation.attributes[ActivityMonitoring::Attributes::AI_BUSINESS_OPERATION_ID], :present?
    refute operation.attributes.key?(ActivityMonitoring::Attributes::FILM_QUALITY_ASSESSMENT_ID)
    refute_includes spans.map(&:attributes).inspect, "private-response"
    refute_includes spans.map(&:attributes).inspect, @quality.name
    assert_empty @film.film_quality_judgments
    assert_empty @film.film_quality_assessments
  end

  test "an exporter failure cannot undo the assessment" do
    @exporter.define_singleton_method(:export) { |*, **| OpenTelemetry::SDK::Trace::Export::FAILURE }
    assessment = assign(film_id: @film.id).fetch(:film_quality_assessment)
    assert_equal "completed", assessment.output.fetch("status")
    assert_equal [ @quality.id ], @film.reload.quality_ids
  end

  test "a stale domain proposal leaves the completed assessment unapplied" do
    client = Client.new(before_answer: -> { @quality.recategorise!(quality_category: quality_categories(:emotional_character)) })
    error = assert_raises(Registry::Errors::AssignmentFailed) { assign(film_id: @film.id, client:) }
    assert_equal :stale_inputs, error.reason
    assessment = @film.film_quality_assessments.sole
    assert_equal "completed", assessment.output.fetch("status")
    assert_empty @film.reload.film_qualities
    operation = @exporter.finished_spans.select { |span| span.name == "Registry::QualityManagement::AssignInitialFilmQualities#call" }.sole
    assert_equal "superseded", operation.attributes.fetch(ActivityMonitoring::Attributes::OUTCOME)
    assert_equal OpenTelemetry::Trace::Status::UNSET, operation.status.code
    assert_equal assessment.film_quality_judgment.provenance.fetch("business_operation_id"), operation.attributes.fetch(ActivityMonitoring::Attributes::AI_BUSINESS_OPERATION_ID)
  end
end
