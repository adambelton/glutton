require "test_helper"

class ActivityMonitoringExporterTest < ActiveSupport::TestCase
  GEN_AI = OpenTelemetry::SemConv::Incubating::GEN_AI
  class CapturingExporter < ActivityMonitoring::Exporter
    attr_reader :wire_payload

    private

    def send_bytes(bytes, timeout:)
      @wire_payload = bytes
      OpenTelemetry::SDK::Trace::Export::SUCCESS
    end
  end

  test "RubyLLM export keeps exception classification while redacting private values" do
    tracer_provider = OpenTelemetry::SDK::Trace::TracerProvider.new
    tracer = tracer_provider.tracer(ActivityMonitoring::Scopes::RUBY_LLM)
    span = tracer.start_span("synthetic chat", attributes: {
      GEN_AI::GEN_AI_REQUEST_MODEL => "synthetic-model",
      GEN_AI::GEN_AI_RESPONSE_MODEL => "private-provider-model",
      GEN_AI::GEN_AI_RESPONSE_FINISH_REASONS => [ "private-finish-reason" ],
      GEN_AI::GEN_AI_TOOL_CALL_ID => "private-tool-call-id",
      GEN_AI::GEN_AI_TOOL_DESCRIPTION => "private-tool-description",
      GEN_AI::GEN_AI_AGENT_DESCRIPTION => "private-agent-description",
      GEN_AI::GEN_AI_CONVERSATION_ID => "private-conversation-id"
    })
    span.record_exception(ArgumentError.new("private-exception-message"))
    span.status = OpenTelemetry::Trace::Status.error("private-status-description")
    span.finish
    original = span.to_span_data

    exporter = CapturingExporter.new(endpoint: "http://localhost:4318/v1/traces", compression: "none")
    assert_equal OpenTelemetry::SDK::Trace::Export::SUCCESS, exporter.export([ original ])

    request = Opentelemetry::Proto::Collector::Trace::V1::ExportTraceServiceRequest.decode(exporter.wire_payload)
    exported = request.resource_spans.first.scope_spans.first.spans.first
    attributes = exported.attributes.to_h { |attribute| [ attribute.key, attribute.value.string_value ] }
    assert_equal({
      GEN_AI::GEN_AI_REQUEST_MODEL => "synthetic-model",
      OpenTelemetry::SemConv::ERROR::ERROR_TYPE => "ArgumentError"
    }, attributes)
    assert_empty exported.events
    assert_equal :STATUS_CODE_ERROR, exported.status.code
    assert_empty exported.status.message
    assert_equal "private-provider-model", original.attributes[GEN_AI::GEN_AI_RESPONSE_MODEL]
    assert_equal 1, original.events.size
  ensure
    tracer_provider&.shutdown
  end
end
