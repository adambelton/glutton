module Foundation
  module AI
    class ExecutionContext
      SCOPE = OpenTelemetry::Context.create_key("glutton.ai.operation")
      INVOCATION = :glutton_ai_invocation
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
        OpenTelemetry::Context.value(SCOPE)
      end

      def self.invocation
        Fiber[INVOCATION]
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

        OpenTelemetry::Context.with_value(SCOPE, self) do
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
        previous = Fiber[INVOCATION]
        Fiber[INVOCATION] = invocation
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
          Fiber[INVOCATION] = previous
        end
      rescue Errors::ExecutionUnavailable
        @unavailable = true
        raise
      end

      private

      def create_execution(resolved_provider: nil, resolved_model: nil, rejected: false)
        span = OpenTelemetry::Trace.current_span.context
        Execution.transaction do
          if @user.present?
            owner = Identity::User.lock.find_by(id: @user.id, deletion_replay_id: @user.deletion_replay_id)
            raise Errors::ExecutionUnavailable, "AI execution owner unavailable" if owner.nil?
          end
          started_at = Time.current
          rejection = rejected ? { status: Execution::Statuses::REJECTED, failure_kind: FailureKinds::PREFLIGHT, completed_at: started_at } : {}
          execution = Execution.create!(**@metadata, **rejection, business_operation_id: @business_operation_id, user: @user, started_at:,
            requested_provider: @requested_provider, requested_model: @requested_model, resolved_provider:, resolved_model:,
            trace_id: (span.hex_trace_id if span.valid?), span_id: (span.hex_span_id if span.valid?))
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
          context = OpenTelemetry::Trace.current_span.context
          return unless context.valid?

          span = OpenTelemetry::Trace.current_span
          span.set_attribute(ActivityMonitoring::Attributes::AI_EXECUTION_ID, @execution.id)
          span.set_attribute(ActivityMonitoring::Attributes::AI_BUSINESS_OPERATION_ID, @execution.business_operation_id)
          span.set_attribute(ActivityMonitoring::Attributes::AI_SPECIALIST, @execution.specialist)
          span.set_attribute(ActivityMonitoring::Attributes::AI_SPECIALIST_OPERATION, @execution.specialist_operation)
          return if @span_recorded

          persist do
            updated = Execution.where(id: @execution.id).update_all(trace_id: context.hex_trace_id, span_id: context.hex_span_id)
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

        def observe(attempt, entry, error:, observed_usage:, raw_response:)
          tokens = entry.succeeded? || observed_usage ? entry.tokens : RubyLLM::Tokens.new
          cost = entry.cost.total if entry.succeeded? || observed_usage
          cost = tokens.reported_cost if error.is_a?(Errors::UnpricedModelResponse)
          response = error.response if error.respond_to?(:response)
          response ||= raw_response
          if entry.provider == "openai" && response.is_a?(Faraday::Response) && response.env&.url.to_s.end_with?("/responses")
            cost = openai_responses_cost(response, tokens)
          end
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
              failure_kind:, tokens:, cost:, cost_source:, **provider_identifiers(response))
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

        private

        # The native tracker can fall back to requested-model pricing when the
        # provider returns an unknown model. Price the observed Responses usage
        # against the returned model's registry entry or a registered alias.
        def openai_responses_cost(response, tokens)
          return tokens.reported_cost if tokens.reported_cost.present?
          return unless tokens.input.is_a?(Integer) && tokens.output.is_a?(Integer)
          return unless response.body.is_a?(Hash) && response.body["model"].is_a?(String)

          model = RubyLLM.models.find(response.body.fetch("model"), provider: :openai, config: RubyLLM.config)
          RubyLLM::Cost.new(tokens:, model:).total
        rescue RubyLLM::ModelNotFoundError
          nil
        end

        def provider_identifiers(response)
          return {} unless response.is_a?(Faraday::Response)

          request_id = response.headers["x-request-id"]
          response_id = response.body["id"] if response.body.is_a?(Hash)
          {
            provider_request_id: (request_id if request_id.is_a?(String) && /\Areq[_-][a-zA-Z0-9-]{1,100}\z/.match?(request_id)),
            provider_response_id: (response_id if response_id.is_a?(String) && /\A(?:resp_|chatcmpl-)[a-zA-Z0-9-]{1,100}\z/.match?(response_id))
          }
        end
      end
    end
  end
end
