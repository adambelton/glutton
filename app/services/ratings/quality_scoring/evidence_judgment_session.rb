module Ratings
  module QualityScoring
    # Evidence and provenance for an assessment, including a retry of domain application.
    class EvidenceJudgmentSession
      MAXIMUM_EVIDENCE_BYTES = 192.kilobytes

      attr_reader :business_operation_id, :requests, :responses

      def initialize(context: nil)
        @context = context
        @business_operation_id = SecureRandom.uuid
        @requests = []
        @responses = []
      end

      def judge(specialist, state:, questions:, phase:)
        model = specialist.model.fetch(:model)
        request = { "model" => model, "state" => state.deep_stringify_keys, "questions" => questions }
        if JSON.generate(request).bytesize > MAXIMUM_EVIDENCE_BYTES
          raise Errors::QualityAssessmentFailed.new(reason: :too_large)
        end

        native_questions = questions.transform_values { |question| question.merge("type" => :probability) }
        judgment = specialist.judge(state, questions: native_questions, context: @context)
        unless Foundation::AI::Compatibility::SystemOneResponse.valid?(judgment, questions:, model:)
          raise Errors::QualityAssessmentFailed.new(reason: :invalid_response)
        end

        @requests << { "phase" => phase, "request" => request }
        @responses << { "phase" => phase, "response" => judgment.raw.body }
        judgment
      rescue RubyLLM::ConfigurationError, RubyLLM::ModelNotFoundError, RubyLLM::Error, NoMethodError => error
        raise if error.is_a?(NoMethodError) && !Foundation::AI::Compatibility::SystemOneResponse.malformed_usage_error?(error)

        reason = Foundation::AI::Compatibility::SystemOneResponse.failure_reason(error)
        raise Errors::QualityAssessmentFailed.new(reason:), cause: nil
      end
    end
  end
end
