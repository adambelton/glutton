module Ratings
  module QualityScoring
    # One allocation and one record of newly sent evidence across both checks
    # and any retry of business application after explicit evidence changes.
    class EvidenceJudgmentSession
      WORKLOAD_SETTINGS = Foundation::AI::TypeSafeRequest::CONFIGURATION.then do |settings|
        settings.slice("input_token_price_usd", "read_timeout_seconds", "request_timeout_seconds")
          .merge(settings.fetch("defaults")).merge(settings.fetch("ratings")).freeze
      end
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

      def configuration(specialist)
        WORKLOAD_SETTINGS.transform_values { |value| value.is_a?(BigDecimal) ? value.to_f : value }
          .merge("model" => specialist.model.fetch(:model))
      end

      def judge(specialist, state:, questions:, phase:, instruction_version:)
        execution = Foundation::AI::ExecutionContext.new(user: @user, business_operation_id:,
          specialist:, specialist_operation: specialist::OPERATION, configuration_version: specialist::CONFIGURATION_VERSION,
          instruction_version:)
        native_questions = questions.transform_values do |question|
          question.merge("type" => { "noul" => :probability }.fetch(question.fetch("type")))
        end

        judgment = @request_policy.run do |context|
          execution.run { specialist.judge(state, questions: native_questions, context:) }
        end
        @requests << { "phase" => phase, "request" => @request_policy.request }
        @responses << { "phase" => phase, "response" => judgment.raw.body }
        judgment
      rescue Foundation::Errors::InvocationFailed => error
        reason = @request_policy.reason || FAILURE_REASONS[error.message]
        raise unless reason

        raise Errors::QualityAssessmentFailed.new(reason:), cause: nil
      end
    end
  end
end
