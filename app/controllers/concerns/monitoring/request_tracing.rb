module Monitoring
  module RequestTracing
    private

    # Rails handles rescue_from outside the action callbacks.
    def process_action(...)
      ActivityMonitoring.http_request("#{self.class.name}##{action_name}", request:) do |operation|
        super.tap { operation.record_http_response(response) }
      end
    end
  end
end
