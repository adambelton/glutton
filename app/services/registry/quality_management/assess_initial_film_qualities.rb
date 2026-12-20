module Registry
  module QualityManagement
    class AssessInitialFilmQualities
      WORKLOAD_SETTINGS = Foundation::AI::TypeSafeRequest::CONFIGURATION.then do |settings|
        settings.slice("input_token_price_usd", "read_timeout_seconds", "request_timeout_seconds")
          .merge(settings.fetch("defaults")).freeze
      end

      VERSIONS = %w[1].freeze
      CURRENT_VERSION = VERSIONS.last

      attr_reader :input, :result

      def initialize(source:, definitions:, categories:, trace_id: nil)
        @source, @definitions, @categories = source, definitions, categories
        @contract = JSON.parse(File.read(File.join(__dir__, "assess_initial_film_qualities_v#{CURRENT_VERSION}.json"))).merge("version" => CURRENT_VERSION)
        @trace_id = trace_id
        @calls, @support, @selected_quality_ids = [], {}, []
        @selection_decisions = []
        @input = []
      end

      def call(workload_settings: WORKLOAD_SETTINGS)
        @workload_settings = workload_settings.dup.freeze
        @business_operation_id = SecureRandom.uuid
        ActivityMonitoring.current_operation_span&.set_ai_business_operation_id(@business_operation_id)
        @policy = Foundation::AI::TypeSafeRequest.new(settings: @workload_settings)
        available_state = {
          "film_title" => source.fetch("title"),
          "source_paragraphs" => source.fetch("wikipedia_context").fetch("source_paragraphs"),
          "evidence_policy" => @contract.fetch("evidence_policy")
        }
        state = @contract.fetch("state_fields").index_with { |field| available_state.fetch(field) }.compact
        questions = definitions.to_h do |definition|
          [ question_id(definition), {
            "type" => @contract.fetch("question_type"),
            "instructions" => @contract.fetch("question_template").gsub("{name}", definition.fetch("name")),
            "criteria" => { "true" => definition.fetch(@contract.fetch("true_criterion_field")),
              "false" => @contract.fetch("false_criterion_template").gsub("{not_sufficient}", definition.fetch("not_sufficient")) }
          } ]
        end
        judgment = answer(state:, questions:)
        definitions.each do |definition|
          id = question_id(definition)
          @support[definition.fetch("id").to_s] = judgment.fetch(id).probability
        end
        @selection_decisions = selection_decisions
        @selected_quality_ids = @selection_decisions.select { |decision| decision.fetch("selected") }
          .map { |decision| decision.fetch("quality_id") }
        @result = build_result.merge("status" => "completed")
        self
      rescue Errors::AssignmentFailed => error
        @result = build_result.merge("status" => "failed", "error" => { "reason" => error.reason.to_s })
        raise
      rescue StandardError
        @result = build_result.merge("status" => "failed", "error" => { "reason" => "unexpected_failure" })
        raise
      end

      private

      attr_reader :source, :definitions, :categories

      def answer(state:, questions:)
        call = { "phase" => "quality-support", "started_at" => Time.current.utc.iso8601 }
        @calls << call
        judgment = judge(state:, questions:)
        call.merge!("status" => "completed", "response" => judgment.raw.body)
        judgment
      rescue Errors::AssignmentFailed => error
        call.merge!("status" => error.request_sent == false ? "not_sent" : "failed",
          "error" => { "reason" => error.reason.to_s })
        call["response"] = error.provider_response unless error.provider_response.nil?
        raise
      rescue StandardError
        call.merge!("status" => @policy.request_sent ? "failed" : "not_sent", "error" => { "reason" => "unexpected_failure" })
        call["response"] = @policy.response unless @policy.response.nil?
        raise
      ensure
        if @policy.request_sent
          @input << { "phase" => "quality-support", "request" => @policy.request }
        end
        call["finished_at"] = Time.current.utc.iso8601
      end

      def judge(state:, questions:)
        execution = Foundation::AI::ExecutionContext.new(user: nil, business_operation_id: @business_operation_id,
          specialist: FilmQualityJudge, specialist_operation: FilmQualityJudge::OPERATION,
          instruction_version: CURRENT_VERSION, configuration_version: FilmQualityJudge::CONFIGURATION_VERSION)
        @policy.judge(FilmQualityJudge, state:, questions:, execution:)
      rescue Foundation::Errors::InvocationFailed => error
        reason = @policy.reason || { "preflight" => :configuration, "timeout" => :timeout,
          "connection" => :transport, "rate_limit" => :rate_limited, "invalid_response" => :invalid_response,
          "provider_error" => :http_error }[error.message]
        raise unless reason

        raise Errors::AssignmentFailed.new(reason:, provider_response: @policy.response, request_sent: @policy.request_sent), cause: nil
      end

      def build_result
        completed_calls = @calls.select { |call| call.fetch("status") == "completed" }
        input_tokens = completed_calls.sum { |call| call.fetch("response").fetch("usage").fetch("input_tokens") }
        requested_model = @policy.request&.fetch("model") || FilmQualityJudge.model.fetch(:model)
        configuration_snapshot = @workload_settings.transform_values { |value| value.is_a?(BigDecimal) ? value.to_f : value }
          .merge("model" => requested_model)
        {
          "assessed_at" => Time.current.utc.iso8601, "source" => source,
          "definitions" => definitions, "categories" => categories,
          "question_policy" => @contract,
          "minimum_support" => @contract.fetch("minimum_support"), "configuration" => { "provider" => configuration_snapshot },
          "model" => completed_calls.last&.dig("response", "model") || requested_model, "trace_id" => @trace_id, "support" => @support, "evidence" => {},
          "selected_quality_ids" => @selected_quality_ids,
          "calls" => @calls, "call_count" => @calls.count { |call| call.fetch("status") != "not_sent" },
          "selection_decisions" => @selection_decisions,
          "usage_complete" => @calls.all? { |call| call.fetch("status") == "completed" },
          "input_tokens" => input_tokens,
          "calculated_cost_usd" => @policy.input_cost(input_tokens).to_f,
          "business_operation_id" => @business_operation_id
        }
      end

      def question_id(definition)
        "quality_#{definition.fetch('id')}"
      end

      def selection_decisions
        categories.flat_map do |category|
          ranked = definitions.select { |definition| definition.fetch("quality_category_id") == category.fetch("id") }
            .sort_by { |definition| [ -@support.fetch(definition.fetch("id").to_s), definition.fetch("id") ] }
          ranked.each_with_index.map do |definition, index|
            quality_id = definition.fetch("id")
            supported = @support.fetch(quality_id.to_s) >= @contract.fetch("minimum_support")
            selected = supported && index < category.fetch("maximum_qualities")
            { "quality_id" => quality_id, "quality_category_id" => category.fetch("id"),
              "support" => @support.fetch(quality_id.to_s), "rank" => index + 1,
              "maximum_qualities" => category.fetch("maximum_qualities"), "selected" => selected,
              "reason" => supported ? (selected ? "selected" : "category_ceiling") : "below_threshold" }
          end
        end
      end
    end
  end
end
