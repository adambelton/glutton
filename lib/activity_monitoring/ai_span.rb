module ActivityMonitoring
  class AiSpan
    def self.record(tracer, name, type:, tags:, input:, environment:, trace_name: nil, version: nil, model: nil, parameters: nil, &block)
      attributes = {
        Attributes::Langfuse::TYPE => type, Attributes::Langfuse::ENVIRONMENT => environment, Attributes::Langfuse::TAGS => tags,
        Attributes::Langfuse::TRACE_NAME => trace_name, Attributes::Langfuse::VERSION => version, Attributes::Langfuse::MODEL => model,
        Attributes::Langfuse::INPUT => input&.to_json, Attributes::Langfuse::PARAMETERS => parameters&.to_json
      }.compact
      session = SpanSession.new(tracer, name, span_class: self, parent: OpenTelemetry::Context.current, attributes:)
      session.record(&block)
    end

    def initialize(span)
      @span = span
    end

    def record_failure(error)
      @span.set_attribute(Attributes::Langfuse::LEVEL, "ERROR")
      @span.status = OpenTelemetry::Trace::Status.error(error.class.name)
    end

    def trace_id
      @span.context.hex_trace_id if @span.context.valid?
    end

    def set_model(model)
      @span.set_attribute(Attributes::Langfuse::MODEL, model)
    end

    def set_output(output)
      @span.set_attribute(Attributes::Langfuse::OUTPUT, output.to_json)
    end

    def set_usage(usage)
      @span.set_attribute(Attributes::Langfuse::USAGE, usage.to_json)
    end

    def set_cost(cost)
      @span.set_attribute(Attributes::Langfuse::COST, cost.to_json)
    end

    def set_response(id:, status:)
      @span.set_attribute(Attributes::Langfuse::RESPONSE_ID, id)
      @span.set_attribute(Attributes::Langfuse::RESPONSE_STATUS, status.to_s)
    end
  end
end
