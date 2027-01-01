class CapturingActivityExporter < ActivityMonitoring::Exporter
  attr_reader :wire_payload

  private

  def send_bytes(bytes, timeout:)
    @wire_payload = bytes
    OpenTelemetry::SDK::Trace::Export::SUCCESS
  end
end
