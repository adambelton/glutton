module ActivityMonitoring
  class OperationSpan
    HEALTHY = :healthy
    OVERDUE = :overdue
    private_constant :HEALTHY, :OVERDUE

    def initialize(span)
      @span = span
    end

    def record_failure(error)
      @span.set_attribute(Attributes::ERROR_TYPE, error.class.name)
      @span.status = OpenTelemetry::Trace::Status.error
    end

    def record_expected_failure(error, outcome:)
      @span.set_attribute(Attributes::REJECTION_TYPE, error.class.name)
      record_outcome(outcome)
    end

    def record_activity(activity)
      @span.set_attribute(Attributes::OPERATION, ACTIVITY_NAMES.fetch(activity))
    end

    def record_outcome(outcome)
      @span.set_attribute(Attributes::OUTCOME, outcome.to_s)
    end

    def record_metadata(**metadata)
      metadata.each { |key, value| @span.set_attribute(OPERATION_METADATA.fetch(key), value) }
    end

    def correlate_ai_execution(execution)
      @span.set_attribute(Attributes::AI_EXECUTION_ID, execution.id)
      record_metadata(business_operation_id: execution.business_operation_id)
      @span.set_attribute(Attributes::AI_SPECIALIST, execution.specialist)
      @span.set_attribute(Attributes::AI_SPECIALIST_OPERATION, execution.specialist_operation)
    end

    def profile_refresh_requested
      @span.set_attribute(Attributes::PROFILE_REFRESH_REQUESTED, true)
    end

    def record_delivery(outcome:, attempt:, age_ms:, error_type:)
      record_outcome(outcome)
      @span.set_attribute(Attributes::ATTEMPT, attempt)
      @span.set_attribute(Attributes::DELIVERY_AGE_MS, age_ms)
      @span.set_attribute(Attributes::ERROR_TYPE, error_type) if error_type.present?
      @span.status = OpenTelemetry::Trace::Status.error if outcome == :failed
    end

    def record_worker_health(waiting)
      record_outcome(waiting.empty? ? HEALTHY : OVERDUE)
      waiting.each do |kind, seconds|
        @span.set_attribute(Attributes::OVERDUE, true)
        @span.set_attribute(Attributes::WORKER_WAIT_SECONDS.fetch(kind), seconds)
      end
    end

    def record_http_response(response)
      @span.set_attribute(Attributes::HTTP_RESPONSE_STATUS, response.status)
      @span.status = OpenTelemetry::Trace::Status.error if response.server_error?
    end
  end
end
