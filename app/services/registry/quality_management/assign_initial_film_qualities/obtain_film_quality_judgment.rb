module Registry
  module QualityManagement
    class AssignInitialFilmQualities
      class ObtainFilmQualityJudgment
        MAXIMUM_EVIDENCE_BYTES = 512.kilobytes

        def initialize(film:, source:, definitions:)
          @film = film
          @source = source
          @definitions = FilmQualityJudgment.inference_definitions(definitions)
          @policy = FilmQualityJudge.question_policy
          @model = FilmQualityJudge.model.fetch(:model)
        end

        def call(context: nil)
          existing = compatible_judgment
          return existing if existing.present?

          result = infer(context:)
          Film.transaction do
            owner = Film.lock.find(@film.id)
            Film.uncached { compatible_judgment } || FilmQualityJudgment.create!(film: owner, input:, model: @model,
              inference_policy_version: @policy.fetch("version"), **result)
          end
        end

        private

        def compatible_judgment
          @film.film_quality_judgments.where(inference_policy_version: @policy.fetch("version"), model: @model)
            .order(:id).detect { |candidate| candidate.input == input }
        end

        def input
          @input ||= begin
            wikipedia = @source.fetch("wikipedia_context")
            available_state = {
              "film_title" => @source.fetch("title"),
              "source_paragraphs" => wikipedia.fetch("source_paragraphs"),
              "evidence_policy" => @policy.fetch("evidence_policy")
            }
            { "source" => FilmQualityJudgment.source_identity(@source), "definitions" => @definitions,
              "state" => @policy.fetch("state_fields").index_with { |field| available_state.fetch(field) }.compact,
              "questions" => questions }
          end
        end

        def questions
          @definitions.to_h do |definition|
            [ "quality_#{definition.fetch('id')}", {
              "type" => @policy.fetch("question_type"),
              "instructions" => @policy.fetch("question_template").gsub("{name}", definition.fetch("name")),
              "criteria" => { "true" => definition.fetch(@policy.fetch("true_criterion_field")),
                "false" => @policy.fetch("false_criterion_template").gsub("{not_sufficient}", definition.fetch("not_sufficient")) }
            } ]
          end
        end

        def infer(context:)
          @operation_id = SecureRandom.uuid
          ActivityMonitoring.record_metadata(business_operation_id: @operation_id)
          @started_at = Time.current.utc.iso8601
          request = { "model" => @model, "state" => input.fetch("state"), "questions" => input.fetch("questions") }
          if JSON.generate(request).bytesize > MAXIMUM_EVIDENCE_BYTES
            raise Errors::AssignmentFailed.new(reason: :too_large, request_sent: false)
          end

          questions = input.fetch("questions")
          native_questions = questions.transform_values { |question| question.merge("type" => :probability) }
          judgment = request_judgment(native_questions, context:)
          unless Foundation::AI::Compatibility::SystemOneResponse.valid?(judgment, questions:, model: @model)
            raise Errors::AssignmentFailed.new(reason: :invalid_response, request_sent: true)
          end

          support = @definitions.to_h do |definition|
            id = definition.fetch("id").to_s
            [ id, judgment.fetch("quality_#{id}").probability ]
          end
          { support:, provenance: provenance.merge("input_tokens" => judgment.tokens.input,
            "output_tokens" => judgment.tokens.output, "calculated_cost_usd" => judgment.cost.total) }
        end

        def request_judgment(questions, context:)
          FilmQualityJudge.judge(input.fetch("state"), questions:, context:)
        rescue RubyLLM::ConfigurationError, RubyLLM::ModelNotFoundError, RubyLLM::Error => error
          reason = Foundation::AI::Compatibility::SystemOneResponse.failure_reason(error)
          raise Errors::AssignmentFailed.new(reason:, request_sent: reason != :configuration), cause: nil
        rescue StandardError
          # Native errors can include provider content. Never forward that text to GoodJob.
          raise Errors::AssignmentFailed.new(reason: :unexpected_failure), cause: nil
        end

        def provenance
          { "question_policy" => @policy, "maximum_evidence_bytes" => MAXIMUM_EVIDENCE_BYTES,
            "business_operation_id" => @operation_id, "trace_id" => ActivityMonitoring.operation_correlation_id,
            "started_at" => @started_at, "finished_at" => Time.current.utc.iso8601,
            "wikipedia" => @source.fetch("wikipedia_context").except("source_paragraphs") }
        end
      end
    end
  end
end
