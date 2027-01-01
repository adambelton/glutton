module Ratings
  module QualityScoring
    class ScoreRatingQualities
      module EvidenceJudgmentRequests
        MAXIMUM_EVIDENCE_BYTES = 192.kilobytes

        private

        def questions_for(qualities, journal_rating_id: nil)
          questions = {}
          qualities.each_key do |id|
            prefix = RatingQualityJudgment.question_prefix(id, journal_rating_id:)
            @policy.fetch("questions").each do |name, template|
              key = "#{prefix}#{name}"
              instructions = template.fetch("instructions").gsub("{rating_id}", @rating.id.to_s)
                .gsub("{quality_id}", id).gsub("{film_reaction}", @rating.reaction)
              questions[key] = template.merge("instructions" => instructions)
            end
          end
          questions
        end

        def infer(state:, questions:, operation_id:, &request)
          if JSON.generate(model: @model, state:, questions:).bytesize > MAXIMUM_EVIDENCE_BYTES
            raise Errors::QualityAssessmentFailed.new(reason: :too_large)
          end

          started_at = Time.current.utc.iso8601
          native = questions.transform_values { |question| question.merge("type" => :probability) }
          result = request_judgment(native, &request)
          unless Foundation::AI::Compatibility::SystemOneResponse.valid?(result, questions:, model: @model)
            raise Errors::QualityAssessmentFailed.new(reason: :invalid_response)
          end

          { model: result.model, inference_policy_version: @policy.fetch("version"),
            probabilities: questions.keys.index_with { |id| result.fetch(id).probability },
            provenance: { "business_operation_id" => operation_id, "trace_id" => ActivityMonitoring.operation_correlation_id,
              "started_at" => started_at, "finished_at" => Time.current.utc.iso8601,
              "input_tokens" => result.tokens.input, "output_tokens" => result.tokens.output,
              "calculated_cost_usd" => result.cost.total } }
        end

        def request_judgment(native)
          yield(native)
        rescue RubyLLM::ConfigurationError, RubyLLM::ModelNotFoundError, RubyLLM::Error => error
          reason = Foundation::AI::Compatibility::SystemOneResponse.failure_reason(error)
          raise Errors::QualityAssessmentFailed.new(reason:), cause: nil
        rescue StandardError
          # Only the native call may expose provider content to GoodJob.
          raise Errors::QualityAssessmentFailed.new(reason: :unexpected_failure), cause: nil
        end
      end
    end
  end
end
