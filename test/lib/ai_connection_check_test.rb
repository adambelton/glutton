require "test_helper"
require Rails.root.join("lib/ai_connection_check")

class AiConnectionCheckTest < ActiveSupport::TestCase
  setup do
    @exporter = OpenTelemetry::SDK::Trace::Export::InMemorySpanExporter.new
    @provider = OpenTelemetry::SDK::Trace::TracerProvider.new
    @provider.add_span_processor(OpenTelemetry::SDK::Trace::Export::SimpleSpanProcessor.new(@exporter))
  end

  teardown { @provider.shutdown }

  test "diagnostic records actual response usage and nested spans without authentication" do
    usage = Struct.new(:input_tokens, :output_tokens, :total_tokens).new(10, 1, 11)
    response = Struct.new(:id, :model, :status, :output_text, :usage).new("response-1", "returned-model", "completed", "OK", usage)
    requests = []
    responses = Object.new
    responses.define_singleton_method(:create) { |**request| requests << request; response }
    client = Struct.new(:responses).new(responses)
    result = AiConnectionCheck.new(client: client, provider: @provider, environment: "test").call(model: "requested-model")
    assert_equal "returned-model", result[:model]
    assert_equal false, requests.first[:store]
    assert_equal 32, requests.first[:max_output_tokens]
    assert_equal "Reply with exactly OK.", requests.sole.fetch(:instructions)
    assert_equal "Verify this API connection.", requests.sole.fetch(:input)
    generation, root = @exporter.finished_spans
    assert_equal "check-ai-connection", root.name
    assert_equal "check-ai-connection", root.attributes.fetch("langfuse.trace.name")
    assert_equal [ "connection-check" ], generation.attributes.fetch("langfuse.trace.tags")
    assert_equal root.span_id, generation.parent_span_id
    assert_equal root.trace_id, generation.trace_id
    assert_equal "generation", generation.attributes["langfuse.observation.type"]
    assert_equal "1", generation.attributes.fetch("langfuse.version")
    assert_equal({ "input" => 10, "output" => 1, "total" => 11 }, JSON.parse(generation.attributes["langfuse.observation.usage_details"]))
    assert_equal "returned-model", generation.attributes["langfuse.observation.model.name"]
    assert_equal "passed", JSON.parse(root.attributes["langfuse.observation.output"])["status"]
    assert generation.attributes.keys.none? { |key| key.match?(/authorization|api_key/i) }
  end

  test "a diagnostic failure restores the application span and isolates the two exporters" do
    original_tracer = ActivityMonitoring.operation_tracer
    application_exporter = OpenTelemetry::SDK::Trace::Export::InMemorySpanExporter.new
    application_provider = OpenTelemetry::SDK::Trace::TracerProvider.new
    application_provider.add_span_processor(ActivityMonitoring::Processor.new(application_exporter))
    ActivityMonitoring.operation_tracer = application_provider.tracer(ActivityMonitoring::Scopes::OPERATIONS)

    responses = Object.new
    responses.define_singleton_method(:create) do |**|
      ActivityMonitoring.current_operation_span.set_outcome("interrupted")
      Identity::Authentication::Authenticate.call(email_address: "private@example.com", password: "private")
      Struct.new(:model, :output_text, :id, :status, :usage).new(
        "returned-model", "private provider response", "response-fixture", :incomplete,
        Struct.new(:input_tokens, :output_tokens, :total_tokens).new(2, 1, 3))
    end
    diagnostic = AiConnectionCheck.new(client: Struct.new(:responses).new(responses), provider: @provider, environment: "test")

    ActivityMonitoring.trace_operation("workflow") do
      assert_raises(RuntimeError) { diagnostic.call(model: "synthetic-model") }
      ActivityMonitoring.trace_operation("recovery") { nil }
    end

    application_provider.force_flush
    command, recovery, workflow = application_exporter.finished_spans
    assert_equal [ "Identity::Authentication::Authenticate.call", "recovery", "workflow" ], [ command, recovery, workflow ].map(&:name)
    assert_equal [ workflow.span_id, workflow.span_id ], [ command, recovery ].map(&:parent_span_id)
    assert_equal "interrupted", workflow.attributes.fetch(ActivityMonitoring::Attributes::OUTCOME)
    generation, assessment = @exporter.finished_spans
    assert_equal [ "check-openai-response", "check-ai-connection" ], @exporter.finished_spans.map(&:name)
    assert_equal assessment.span_id, generation.parent_span_id
    assert_not_equal workflow.trace_id, assessment.trace_id
    assert_equal [ "connection-check" ], generation.attributes.fetch("langfuse.trace.tags")
    assert_equal({ "input" => 2, "output" => 1, "total" => 3 }, JSON.parse(generation.attributes.fetch("langfuse.observation.usage_details")))
    @exporter.finished_spans.each do |span|
      assert_equal OpenTelemetry::Trace::Status::ERROR, span.status.code
      assert_empty Array(span.events)
      refute_includes span.status.description, "private"
    end
  ensure
    ActivityMonitoring.operation_tracer = original_tracer
    application_provider&.shutdown
  end

  test "request failures remain failures but secret-bearing exception text is not exported" do
    responses = Object.new
    responses.define_singleton_method(:create) { |**| raise "private request secret" }
    client = Struct.new(:responses).new(responses)
    assert_raises(RuntimeError) { AiConnectionCheck.new(client: client, provider: @provider, environment: "test").call(model: "model") }
    assert_equal 2, @exporter.finished_spans.size
    @exporter.finished_spans.each do |span|
      assert_equal OpenTelemetry::Trace::Status::ERROR, span.status.code
      assert_empty Array(span.events)
      assert_not_includes span.status.description, "private request secret"
    end
  end
end
