module ActivityMonitoring
  # A Rails notification starts and finishes in separate callbacks. Block-based
  # callers use the same lifecycle, including restoration of the enclosing span.
  class SpanSession
    def initialize(tracer, name, span_class:, parent:, attributes:, links: [], kind: :internal, business_operation: false)
      @span = tracer.start_span(name, with_parent: parent, attributes:, links:, kind:)
      @record = span_class.new(@span)
      context = OpenTelemetry::Trace.context_with_span(@span, parent_context: parent)
      context = context.set_value(OPERATION_CONTEXT, context) if business_operation
      @token = OpenTelemetry::Context.attach(context)
    end

    def record(expected_failure: nil)
      yield @record
    rescue StandardError => error
      failure = error
      outcome = expected_failure&.call(error)
      raise
    ensure
      finish(error: failure, expected_failure: outcome)
    end

    def finish(error: nil, expected_failure: false)
      if error
        if expected_failure
          outcome = expected_failure == true ? BusinessOutcomes::REJECTED : expected_failure
          @record.record_expected_failure(error, outcome:)
        else
          @record.record_failure(error)
        end
      end
    ensure
      OpenTelemetry::Context.detach(@token)
      @span.finish
    end
  end
end
