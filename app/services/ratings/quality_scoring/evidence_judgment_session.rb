module Ratings
  module QualityScoring
    # One allocation and one record of newly sent evidence across both checks
    # and any retry of business application after explicit evidence changes.
    class EvidenceJudgmentSession
      WORKLOAD_SETTINGS = {
        "maximum_requests" => 4, "maximum_cost_usd" => BigDecimal("0.02"),
        "maximum_request_bytes" => 192.kilobytes, "maximum_response_bytes" => 2.megabytes
      }.freeze
      FAILURE_REASONS = { "preflight" => :configuration, "timeout" => :timeout, "connection" => :transport,
        "rate_limit" => :rate_limited, "invalid_response" => :invalid_response, "provider_error" => :http_error }.freeze

      attr_reader :business_operation_id, :requests, :responses

      def initialize(user:)
        @user = user
        @business_operation_id = SecureRandom.uuid
        @request_policy = Foundation::AI::TypeSafeRequest.new(settings: WORKLOAD_SETTINGS)
        @requests = []
        @responses = []
      end

      def judge(specialist, state:, questions:, phase:, instruction_version:)
        execution = Foundation::AI::ExecutionContext.new(user: @user, business_operation_id:,
          specialist:, specialist_operation: specialist::OPERATION, configuration_version: specialist::CONFIGURATION_VERSION,
          instruction_version:)
        judgment = @request_policy.judge(specialist, state:, questions:, execution:)
        @requests << { "phase" => phase, "request" => @request_policy.request }
        @responses << { "phase" => phase, "response" => @request_policy.response }
        [ judgment, @request_policy ]
      rescue Foundation::Errors::InvocationFailed => error
        reason = @request_policy.reason || FAILURE_REASONS[error.message]
        raise unless reason

        raise Errors::QualityAssessmentFailed.new(reason:), cause: nil
      end
    end
  end
end
