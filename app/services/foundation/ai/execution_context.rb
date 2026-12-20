module Foundation
  module AI
    class ExecutionContext
      SCOPE = :glutton_ai_execution
      INVOCATION = :glutton_ai_invocation
      private_constant :SCOPE, :INVOCATION
      IDENTIFIER = /\A[a-zA-Z0-9][a-zA-Z0-9_.:\/-]{0,127}\z/
      UUID = /\A[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}\z/i

      module FailureKinds
        PREFLIGHT = "preflight".freeze
        TIMEOUT = "timeout".freeze
        CONNECTION = "connection".freeze
        RATE_LIMIT = "rate_limit".freeze
        CANCELLED = "cancelled".freeze
        PROVIDER_ERROR = "provider_error".freeze
        INVOCATION_ERROR = "invocation_error".freeze
        INVALID_RESPONSE = "invalid_response".freeze
        INTERRUPTED = "interrupted".freeze
      end
      private_constant :FailureKinds

      def self.current
        Thread.current[SCOPE]
      end

      def self.invocation
        Thread.current[INVOCATION]
      end

      def self.require_autocommit!
        Execution.with_connection do |connection|
          raise Errors::ExecutionUnavailable, "AI invocation requires an autocommit boundary" if connection.transaction_open?
        end
      end

      def self.failure_kind(error)
        case error
        when RubyLLM::ConfigurationError, RubyLLM::ModelNotFoundError, ArgumentError then FailureKinds::PREFLIGHT
        when Faraday::TimeoutError, Timeout::Error then FailureKinds::TIMEOUT
        when RubyLLM::ConnectionError
          error.timeout? ? FailureKinds::TIMEOUT : FailureKinds::CONNECTION
        when Faraday::ConnectionFailed then FailureKinds::CONNECTION
        when RubyLLM::RateLimitError then FailureKinds::RATE_LIMIT
        when RubyLLM::CancelledError then FailureKinds::CANCELLED
        when RubyLLM::Error
          status = error.response&.status
          status&.between?(200, 299) ? FailureKinds::INVALID_RESPONSE : FailureKinds::PROVIDER_ERROR
        else FailureKinds::INVOCATION_ERROR
        end
      end

      def initialize(user:, business_operation_id:, specialist:, specialist_operation:,
        configuration_version: nil, instruction_version: nil, schema_version: nil, capture_content: false, capture_input: nil)
        @user = user
        @business_operation_id = business_operation_id
        @specialist = specialist
        @metadata = { specialist: specialist.name, specialist_operation:, configuration_version:, instruction_version:, schema_version: }.compact
        unless UUID.match?(business_operation_id) && specialist.name.present? && @metadata.values.all? { |value| IDENTIFIER.match?(value) }
          raise ArgumentError, "AI execution metadata requires a UUID and static identifiers"
        end
        if capture_content && (user.nil? || capture_input.nil?)
          raise ArgumentError, "AI content capture requires an owner and explicit input"
        end
        @capture_input = capture_input if capture_content
      end

      # Forward yielded options to the native API when overriding the specialist's selection.
      # A domain validates and applies the returned result after this call.
      def run(preflight: nil, provider: nil, model: nil, &block)
        selection = { provider:, model: }.compact
        if selection.any? && !(selection.size == 2 && IDENTIFIER.match?(provider.to_s) && IDENTIFIER.match?(model))
          raise ArgumentError, "AI model overrides require exact provider and model identifiers"
        end

        dup.run_operation(preflight:, selection:, &block)
      end

      protected

      def run_operation(preflight:, selection:)
        self.class.require_autocommit!
        @override = selection.transform_values(&:to_s) if selection.any?
        declared = @override || @specialist.model
        @requested_provider = declared[:provider].to_s if declared[:provider].is_a?(String) || declared[:provider].is_a?(Symbol)
        @requested_model = declared[:model] if declared[:model].is_a?(String)

        # Thread#[] is fiber-local and is not inherited by newly created fibers.
        previous = Thread.current[SCOPE]
        Thread.current[SCOPE] = self
        begin
          preflight&.call
          yield(**selection).tap { raise Errors::ExecutionUnavailable if @unavailable }
        rescue Errors::ExecutionUnavailable
          raise
        rescue StandardError => error
          raise Errors::ExecutionUnavailable, "AI execution accounting failed", cause: nil if @unavailable

          if @invocation_started
            raise Errors::InvocationFailed, self.class.failure_kind(error), cause: nil
          end

          # Validation and model resolution may fail before RubyLLM opens an invocation.
          if @requested_model.present?
            create_execution(rejected: true)
          end
          raise Errors::InvocationFailed, FailureKinds::PREFLIGHT, cause: nil
        ensure
          Thread.current[SCOPE] = previous
        end
      end

      public

      def invoke(provider:, model:)
        raise Errors::ExecutionUnavailable if @unavailable

        self.class.require_autocommit!
        @invocation_started = true
        resolved_provider = provider.to_s
        mismatch = @override.present? && @override != { provider: resolved_provider, model: }
        execution = create_execution(resolved_provider:, resolved_model: model, rejected: mismatch)
        raise ArgumentError, "Resolved AI selection differs from the requested override" if mismatch

        invocation = Invocation.new(execution)
        previous = Thread.current[INVOCATION]
        Thread.current[INVOCATION] = invocation
        begin
          result = yield
          invocation.verify_persistence!
          invocation.persist do
            execution.finish!(status: Execution::Statuses::SUCCEEDED)
          end
          result
        rescue Errors::ExecutionUnavailable
          raise
        rescue StandardError => error
          invocation.verify_persistence!
          invocation.persist do
            status = invocation.attempted? ? Execution::Statuses::FAILED : Execution::Statuses::REJECTED
            execution.finish!(status:, failure_kind: self.class.failure_kind(error))
          end
          raise
        ensure
          Thread.current[INVOCATION] = previous
        end
      rescue Errors::ExecutionUnavailable
        @unavailable = true
        raise
      end

      private

      def create_execution(resolved_provider: nil, resolved_model: nil, rejected: false)
        trace = ActivityMonitoring.model_execution_reference
        Execution.transaction do
          if @user.present?
            owner = Identity::User.lock.find_by(id: @user.id, deletion_replay_id: @user.deletion_replay_id)
            raise Errors::ExecutionUnavailable, "AI execution owner unavailable" if owner.nil?
          end
          started_at = Time.current
          rejection = rejected ? { status: Execution::Statuses::REJECTED, failure_kind: FailureKinds::PREFLIGHT, completed_at: started_at } : {}
          execution = Execution.create!(**@metadata, **rejection, business_operation_id: @business_operation_id, user: @user, started_at:,
            requested_provider: @requested_provider, requested_model: @requested_model, resolved_provider:, resolved_model:,
            trace_id: trace&.trace_id, span_id: trace&.span_id)
          if @capture_input
            ExecutionContent.create!(execution:, input: @capture_input)
          end
          execution
        end
      rescue ActiveRecord::ActiveRecordError
        raise Errors::ExecutionUnavailable, "AI execution admission failed", cause: nil
      end

      class Invocation
        def initialize(execution)
          @execution = execution
        end

        def correlate!
          trace = ActivityMonitoring.correlate_ai_execution(@execution)
          return if trace.nil? || @span_recorded

          persist do
            updated = Execution.where(id: @execution.id).update_all(trace_id: trace.trace_id, span_id: trace.span_id)
            raise Errors::ExecutionUnavailable if updated.zero?
          end
          @span_recorded = true
        end

        def start_attempt(entry)
          verify_persistence!
          ExecutionContext.require_autocommit!
          @attempted = true
          persist { @execution.attempts.create!(provider: entry.provider, model: entry.model, started_at: Time.current) }
        end

        def attempted?
          @attempted
        end

        def observe(attempt, entry, error:, response:, tokens:, cost:, **provider_identifiers)
          cost_source = tokens.reported_cost.nil? ? ExecutionAttempt::CostSources::ESTIMATED : ExecutionAttempt::CostSources::REPORTED unless cost.nil?
          responded = entry.succeeded? || response.present?
          failure_kind = if !entry.succeeded? && response&.status.to_i.between?(200, 299)
            FailureKinds::INVALID_RESPONSE
          elsif entry.cancelled? && error.nil?
            FailureKinds::INTERRUPTED
          elsif !entry.succeeded?
            ExecutionContext.failure_kind(error)
          end

          persist do
            attempt.observe!(status: entry.status.to_s, delivery: (responded ? ExecutionAttempt::DeliveryOutcomes::RESPONDED : ExecutionAttempt::DeliveryOutcomes::UNKNOWN),
              failure_kind:, tokens:, cost:, cost_source:, **provider_identifiers)
          end
        end

        def record_output
          persist do
            content = ExecutionContent.find_by(execution_id: @execution.id)
            content&.record_output!(yield) if content.present?
          end
        end

        def verify_persistence!
          raise Errors::ExecutionUnavailable, "AI execution accounting failed" if @persistence_failed
        end

        def persist
          yield
        rescue ActiveRecord::ActiveRecordError, Errors::ExecutionUnavailable
          @persistence_failed = true
          raise Errors::ExecutionUnavailable, "AI execution accounting failed", cause: nil
        end
      end
    end
  end
end
