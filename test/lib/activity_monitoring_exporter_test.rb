require "test_helper"

class ActivityMonitoringExporterTest < ActiveSupport::TestCase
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
      "gen_ai.request.model" => "synthetic-model",
      "gen_ai.response.model" => "private-provider-model",
      "gen_ai.tool.description" => "private-tool-description"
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
    assert_equal({ "gen_ai.request.model" => "synthetic-model", "error.type" => "ArgumentError" }, attributes)
    assert_empty exported.events
    assert_equal :STATUS_CODE_ERROR, exported.status.code
    assert_empty exported.status.message
    assert_equal "private-provider-model", original.attributes["gen_ai.response.model"]
    assert_equal 1, original.events.size
  ensure
    tracer_provider&.shutdown
  end
end
