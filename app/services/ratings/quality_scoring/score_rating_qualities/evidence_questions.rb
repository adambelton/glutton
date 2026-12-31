module Ratings
  module QualityScoring
    class ScoreRatingQualities
      module EvidenceQuestions
        MAXIMUM_EVIDENCE_BYTES = 192.kilobytes

        private

        def questions_for(qualities, prefix: "")
          questions = {}
          qualities.each_key do |id|
            @policy.fetch("questions").each do |name, template|
              key = "#{prefix}quality_#{id}_#{name}"
              instructions = template.fetch("instructions").gsub("{rating_id}", @rating.id.to_s)
                .gsub("{quality_id}", id).gsub("{film_reaction}", @rating.reaction)
              questions[key] = template.merge("instructions" => instructions)
            end
          end
          questions
        end

        def infer(state:, questions:, operation_id:)
          if JSON.generate(model: @model, state:, questions:).bytesize > MAXIMUM_EVIDENCE_BYTES
            raise Errors::QualityAssessmentFailed.new(reason: :too_large)
          end

          started_at = Time.current.utc.iso8601
          native = questions.transform_values { |question| question.merge("type" => :probability) }
          result = yield(native)
          unless Foundation::AI::Compatibility::SystemOneResponse.valid?(result, questions:, model: @model)
            raise Errors::QualityAssessmentFailed.new(reason: :invalid_response)
          end

          { model: result.model, inference_policy_version: @policy.fetch("version"),
            probabilities: questions.keys.index_with { |id| result.fetch(id).probability },
            provenance: { "business_operation_id" => operation_id, "trace_id" => ActivityMonitoring.operation_correlation_id,
              "started_at" => started_at, "finished_at" => Time.current.utc.iso8601,
              "input_tokens" => result.tokens.input, "output_tokens" => result.tokens.output,
              "calculated_cost_usd" => result.cost.total } }
        rescue RubyLLM::ConfigurationError, RubyLLM::ModelNotFoundError, RubyLLM::Error => error
          reason = Foundation::AI::Compatibility::SystemOneResponse.failure_reason(error)
          raise Errors::QualityAssessmentFailed.new(reason:), cause: nil
        rescue Errors::QualityAssessmentFailed
          raise
        rescue StandardError
          raise Errors::QualityAssessmentFailed.new(reason: :unexpected_failure), cause: nil
        end
      end
    end
  end
end
