module Monitoring
  module RequestTracing
    private

    # Rails handles rescue_from outside the action callbacks.
    def process_action(...)
      ActivityMonitoring.trace_http_request("#{self.class.name}##{action_name}", request:) do |span|
        super.tap { span&.set_http_response(response) }
      end
    end
  end
end
