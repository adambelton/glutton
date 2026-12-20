require "test_helper"

module Foundation
  module AI
    class ExecutionContextTest < ActiveSupport::TestCase
      self.use_transactional_tests = false

      PRIVATE_TEXT = "PRIVATE_SENTINEL_DO_NOT_EXPORT"
      CHAT_MODEL = "gpt-4.1-mini"
      JUDGE_MODEL = "jev-1.14.0"

      class Summarize < RubyLLM::Agent
        model CHAT_MODEL, provider: :openai, protocol: :chat_completions
        instructions "Return a one-line summary."
        schema do
          string :summary
        end
      end

      class AdaptiveSummary < Summarize
        inputs :select_model
        model(provider: :openai, protocol: :chat_completions) { select_model.call }
      end

      class CheckSignal < RubyLLM::Judge
        model JUDGE_MODEL, provider: :typesafe, assume_model_exists: true
      end

      class Lookup < RubyLLM::Tool
        description "Return a synthetic reference."

        def execute
          "synthetic reference"
        end
      end

      class StubAdapter < Faraday::Adapter
        def call(env)
          super
          responder = Thread.current.thread_variable_get(:glutton_ai_test_responder)
          raise "Missing synthetic provider response" unless responder

          status, response, headers = responder.call(env)
          save_response(env, status, JSON.generate(response), { "Content-Type" => "application/json" }.merge(headers || {}))
          @app.call(env)
        end
      end

      setup do
        @owner = Identity::UserGuest.create!
        @business_operation_id = SecureRandom.uuid
        @previous_provider = OpenTelemetry.tracer_provider
        @provider = OpenTelemetry::SDK::Trace::TracerProvider.new
        OpenTelemetry.tracer_provider = @provider
        @exporter = OpenTelemetry::SDK::Trace::Export::InMemorySpanExporter.new
        @provider.add_span_processor(OpenTelemetry::SDK::Trace::Export::SimpleSpanProcessor.new(@exporter))
      end

      teardown do
        with_response(nil)
        Execution.where(business_operation_id: @business_operation_id).delete_all
        Identity::User.find_by(id: @owner.id)&.destroy_with_activity! if @owner
        @provider.shutdown
        OpenTelemetry.tracer_provider = @previous_provider
      end

      test "a structured native agent persists one execution and one estimated charge without capturing content" do
        with_response do |request|
          assert_equal "/v1/chat/completions", request.url.path
          body = JSON.parse(request.body)
          assert_equal CHAT_MODEL, body.fetch("model")
          assert body.dig("response_format", "json_schema", "strict")
          assert_equal "Bearer fake-openai", request.request_headers["Authorization"]
          assert_equal "pending", execution.attempts.sole.status
          [ 200, chat_reply.merge(id: "chatcmpl-example"), { "x-request-id" => "req_example" } ]
        end

        result = @provider.tracer("glutton.operations").in_span("synthetic operation") { run_agent }

        assert_equal({ "summary" => PRIVATE_TEXT }, JSON.parse(result.content))
        assert_equal "succeeded", execution.status
        assert_equal Summarize.name, execution.specialist
        assert_equal [ "openai", CHAT_MODEL, "openai", CHAT_MODEL ],
          execution.values_at(:requested_provider, :requested_model, :resolved_provider, :resolved_model)
        assert_equal [ 15, 4, "estimated" ], execution.attempts.sole.values_at(:input_tokens, :output_tokens, :cost_source)
        assert_operator execution.attempts.sole.cost_usd, :>, 0
        assert_equal %w[req_example chatcmpl-example], execution.attempts.sole.values_at(:provider_request_id, :provider_response_id)
        assert_nil ExecutionContent.find_by(execution:)
        spans = @exporter.finished_spans
        chat = spans.select { |span| span.name.start_with?("chat ") }.sole
        assert_equal execution.id, chat.attributes[ActivityMonitoring::Attributes::AI_EXECUTION_ID]
        assert_equal @business_operation_id, chat.attributes[ActivityMonitoring::Attributes::AI_BUSINESS_OPERATION_ID]
        assert_equal execution.trace_id, chat.hex_trace_id
        assert_equal execution.span_id, chat.hex_span_id
        assert_equal spans.find { |span| span.name == "synthetic operation" }.trace_id, chat.trace_id
        assert spans.any? { |span| span.name.start_with?("invoke_agent ") }
        refute_includes spans.map { |span| [ span.name, span.attributes, span.events ] }.inspect, PRIVATE_TEXT
      end

      test "a native judgment receives dynamic questions and protects retained content by account" do
        with_response do |request|
          assert_equal "/v1/systemone", request.url.path
          body = JSON.parse(request.body)
          assert_equal "Bearer fake-typesafe", request.request_headers["Authorization"]
          assert_equal JUDGE_MODEL, body.fetch("model")
          assert_equal({ "message" => PRIVATE_TEXT }, body.fetch("state"))
          assert_equal "noul", body.fetch("questions").fetch("signal_a").fetch("type")
          [ 200, judgment_reply ]
        end
        result = run_judge(capture_input: { "message" => PRIVATE_TEXT })

        assert_in_delta 0.82, result[:signal_a].probability
        assert_equal "succeeded", execution.status
        assert_equal 24, execution.attempts.sole.input_tokens
        assert_in_delta 0.000001008, execution.attempts.sole.cost_usd, 0.000000001
        assert_equal "estimated", execution.attempts.sole.cost_source
        assert_equal 1, @exporter.finished_spans.count { |span| span.name.start_with?("judgment ") }
        other = Identity::UserGuest.create!
        assert_raises(ActiveRecord::RecordNotFound) do
          ExecutionContent.read_for!(user: other, execution_id: execution.id)
        end
        assert_raises(ActiveRecord::RecordNotFound) do
          ExecutionContent.delete_for!(user: other, execution_id: execution.id)
        end
        retained = ExecutionContent.read_for!(user: @owner, execution_id: execution.id)
        assert_equal PRIVATE_TEXT, retained.dig(:input, "message")
        assert_equal 0.82, retained.dig(:output, "answers", "signal_a", "probability")
        ExecutionContent.delete_for!(user: @owner, execution_id: execution.id)
        assert_equal 1, execution.attempts.count
        assert_nil ExecutionContent.find_by(execution:)
      ensure
        other&.destroy_with_activity!
      end

      test "preflight rejection creates zero attempts and external dispatch requires autocommit" do
        error = assert_raises(Errors::InvocationFailed) do
          context.run(preflight: -> { raise ArgumentError, PRIVATE_TEXT }) { flunk "dispatched after failed preflight" }
        end
        assert_equal "preflight", error.message
        assert_nil error.cause
        assert_equal "rejected", execution.status
        assert_equal [ "openai", CHAT_MODEL, nil, nil ],
          execution.values_at(:requested_provider, :requested_model, :resolved_provider, :resolved_model)
        assert_empty execution.attempts

        ApplicationRecord.transaction do
          assert_raises(Errors::ExecutionUnavailable) { context.run { flunk "dispatched inside a transaction" } }
        end
      end

      test "an agent uses a single explicit override for dispatch and preflight" do
        alternate = "gpt-4.1-nano"
        with_response do |request|
          assert_equal alternate, JSON.parse(request.body).fetch("model")
          [ 200, chat_reply(model: alternate) ]
        end
        context.run(provider: :openai, model: alternate) do |**selection|
          Summarize.new(context: llm, protocol: :chat_completions, **selection).ask(PRIVATE_TEXT)
        end
        assert_equal [ alternate, alternate, alternate ],
          [ execution.requested_model, execution.resolved_model, execution.attempts.sole.model ]

        missing_model = "model-unavailable-for-synthetic-test"
        rejected_id = SecureRandom.uuid
        with_response { flunk "dispatched with an unresolved selection" }
        assert_raises(Errors::InvocationFailed) do
          context(business_operation_id: rejected_id).run(provider: :openai, model: missing_model) do |**selection|
            Summarize.new(context: llm, **selection).ask(PRIVATE_TEXT)
          end
        end
        rejected = execution_for(rejected_id)
        assert_equal [ "rejected", "openai", missing_model, nil ],
          rejected.values_at(:status, :requested_provider, :requested_model, :resolved_model)
        assert_empty rejected.attempts
      ensure
        Execution.where(business_operation_id: rejected_id).delete_all if rejected_id
      end

      test "a judge override is forwarded once and records the actual selection" do
        alternate = "jev-synthetic-override"
        with_response do |request|
          assert_equal alternate, JSON.parse(request.body).fetch("model")
          [ 200, judgment_reply.merge(model: alternate) ]
        end

        result = context(specialist: CheckSignal).run(provider: :typesafe, model: alternate) do |**selection|
          CheckSignal.judge({ "message" => PRIVATE_TEXT }, context: llm, questions: signal_questions, **selection)
        end
        assert_in_delta 0.82, result[:signal_a].probability
        assert_equal [ alternate, alternate, alternate ],
          [ execution.requested_model, execution.resolved_model, execution.attempts.sole.model ]
      end

      test "an override that was not forwarded is rejected before provider dispatch" do
        with_response { flunk "dispatched despite selection mismatch" }
        assert_raises(Errors::InvocationFailed) do
          context.run(provider: :openai, model: "gpt-4.1-nano") { Summarize.new(context: llm).ask(PRIVATE_TEXT) }
        end
        assert_equal [ "rejected", "gpt-4.1-nano", CHAT_MODEL ],
          execution.values_at(:status, :requested_model, :resolved_model)
        assert_empty execution.attempts
      end

      test "native dynamic selection is resolved once and early failures do not invent a model" do
        selections = 0
        with_response { [ 200, chat_reply ] }
        context(specialist: AdaptiveSummary).run do
          select_model = -> { selections += 1; CHAT_MODEL }
          AdaptiveSummary.new(context: llm, select_model:).ask(PRIVATE_TEXT)
        end
        assert_equal 1, selections
        assert_equal [ nil, CHAT_MODEL ], execution.values_at(:requested_model, :resolved_model)

        with_response { flunk "dispatched after unresolved preflight" }
        assert_no_difference "Execution.count" do
          assert_raises(Errors::InvocationFailed) do
            context(specialist: AdaptiveSummary).run do
              select_model = -> { raise ArgumentError, PRIVATE_TEXT }
              AdaptiveSummary.new(context: llm, select_model:).ask(PRIVATE_TEXT)
            end
          end
        end
      end

      test "distinct specialists can share business correlation and retain their own operations" do
        with_response { |request| [ 200, request.url.path == "/v1/systemone" ? judgment_reply : chat_reply ] }
        run_agent
        run_judge

        executions = Execution.where(business_operation_id: @business_operation_id)
        assert_equal [ [ CheckSignal.name, "verify_signal" ], [ Summarize.name, "summarize" ] ],
          executions.order(:specialist).pluck(:specialist, :specialist_operation)
        assert_equal 2, ExecutionAttempt.where(execution: executions).count
      end

      test "nested operations and a replaced trace context preserve execution admission and restore scopes" do
        previous_tracer = ActivityMonitoring.operation_tracer
        ActivityMonitoring.operation_tracer = @provider.tracer(ActivityMonitoring::Scopes::OPERATIONS)
        judge_id = SecureRandom.uuid
        rejected_id = SecureRandom.uuid
        with_response do |env|
          [ 200, env.url.path.end_with?("/systemone") ? judgment_reply : chat_reply ]
        end

        propagated = ActivityMonitoring.operation("publisher") { ActivityMonitoring.correlation_reference }
        ActivityMonitoring.operation("outer business operation") do
          context.run do
            outer = ExecutionContext.current
            ActivityMonitoring.operation("inner business operation", parent: propagated) do
              assert_same outer, ExecutionContext.current
              context(specialist: CheckSignal, specialist_operation: "verify_signal", business_operation_id: judge_id).run do
                CheckSignal.judge("Synthetic input", questions: signal_questions, context: llm)
              end
              assert_same outer, ExecutionContext.current

              assert_raises(Errors::InvocationFailed) do
                context(business_operation_id: rejected_id).run(preflight: -> { raise ArgumentError }) do
                  flunk "Rejected execution reached RubyLLM"
                end
              end
              assert_same outer, ExecutionContext.current
              OpenTelemetry::Context.with_current(OpenTelemetry::Context.empty) do
                Summarize.new(context: llm).ask("Synthetic input")
              end
            end
          end
        end

        judgment = execution_for(judge_id)
        [ execution, judgment ].each do |record|
          assert_equal "succeeded", record.status
          assert_equal "succeeded", record.attempts.sole.status
        end
        publisher = @exporter.finished_spans.find { |span| span.name == "publisher" }
        assert_equal publisher.hex_trace_id, judgment.trace_id
        assert_not_equal publisher.hex_trace_id, execution.trace_id
        rejected = execution_for(rejected_id)
        assert_equal "rejected", rejected.status
        assert_empty rejected.attempts
        assert_nil ExecutionContext.current
        assert_nil ExecutionContext.invocation
      ensure
        ActivityMonitoring.operation_tracer = previous_tracer
      end

      test "a fiber created during a native attempt starts with independent execution state" do
        previous_tracer = ActivityMonitoring.operation_tracer
        ActivityMonitoring.operation_tracer = nil
        independent_id = SecureRandom.uuid
        independent = nil
        with_response do
          independent = Fiber.new do
            assert_nil ExecutionContext.current
            assert_nil ExecutionContext.invocation
            context(business_operation_id: independent_id).run { Summarize.new(context: llm).ask("Independent input") }
          end
          [ 200, chat_reply ]
        end

        context.run do
          Summarize.new(context: llm).ask("Outer input")
          assert_nil ExecutionContext.invocation
          outer = ExecutionContext.current
          with_response { [ 200, chat_reply ] }
          independent.resume
          assert_same outer, ExecutionContext.current
        end

        [ execution, execution_for(independent_id) ].each do |record|
          assert_equal "succeeded", record.status
          assert_equal "succeeded", record.attempts.sole.status
        end
        assert_nil ExecutionContext.current
      ensure
        ActivityMonitoring.operation_tracer = previous_tracer
      end

      test "system-owned execution supports accounting with content capture unavailable" do
        operation = { user: nil, business_operation_id: @business_operation_id, specialist: Summarize,
          specialist_operation: "summarize" }
        assert_raises(ArgumentError) do
          ExecutionContext.new(**operation, capture_content: true, capture_input: { "text" => PRIVATE_TEXT })
        end

        with_response { [ 200, chat_reply ] }
        ExecutionContext.new(**operation).run { Summarize.new(context: llm).ask(PRIVATE_TEXT) }
        assert_nil execution.user_id
        assert_equal "succeeded", execution.status
        assert_nil ExecutionContent.find_by(execution:)
      end

      test "unscoped native agent and judge return results without Foundation persistence" do
        with_response { |request| [ 200, request.url.path == "/v1/systemone" ? judgment_reply : chat_reply ] }
        client = llm
        assert_no_difference [ "Execution.count", "ExecutionAttempt.count", "ExecutionContent.count" ] do
          assert_equal PRIVATE_TEXT, JSON.parse(Summarize.new(context: client).ask(PRIVATE_TEXT).content).fetch("summary")
          result = CheckSignal.judge({ "message" => PRIVATE_TEXT }, context: client, questions: signal_questions)
          assert_in_delta 0.82, result[:signal_a].probability
        end
      end

      test "execution history survives rollback of a later domain write" do
        with_response { [ 200, chat_reply ] }
        run_agent
        ApplicationRecord.transaction do
          Identity::UserGuest.create!
          raise ActiveRecord::Rollback
        end
        assert_equal "succeeded", execution.status
        assert_equal 1, execution.attempts.count
      end

      test "persists each retry before sending it and counts only observed usage" do
        provider_calls = 0
        with_response do
          provider_calls += 1
          assert_equal provider_calls, execution.attempts.count
          provider_calls == 1 ? [ 500, { error: { message: PRIVATE_TEXT } } ] : [ 200, chat_reply ]
        end
        run_agent(retries: 1)

        failed, succeeded = execution.attempts.order(:started_at).to_a
        assert_equal [ "failed", "responded", nil ], failed.values_at(:status, :delivery, :cost_usd)
        assert_equal 15, succeeded.input_tokens
        assert_equal 15, execution.attempts.sum(:input_tokens)
        assert_equal 2, provider_calls
      end

      test "model fallback stays in one logical invocation" do
        alternate = "gpt-4.1-nano"
        with_response do |request|
          if JSON.parse(request.body).fetch("model") == CHAT_MODEL
            [ 503, { error: { message: PRIVATE_TEXT } } ]
          else
            [ 200, chat_reply(model: alternate) ]
          end
        end
        run_agent do |agent|
          agent.with_fallbacks(alternate)
        end
        assert_equal "succeeded", execution.status
        assert_equal [ CHAT_MODEL, CHAT_MODEL ], execution.values_at(:requested_model, :resolved_model)
        assert_equal [ CHAT_MODEL, alternate ], execution.attempts.order(:started_at).pluck(:model)
      end

      test "a tool round creates a separate execution correlated to the same operation" do
        calls = 0
        with_response do
          calls += 1
          if calls == 1
            tool_calls = [ { id: "call_synthetic", type: "function", function: { name: "lookup", arguments: "{}" } } ]
            [ 200, chat_reply(message: { role: "assistant", content: nil, tool_calls: }, finish: "tool_calls") ]
          else
            [ 200, chat_reply ]
          end
        end
        run_agent { |agent| agent.with_tools(Lookup) }

        assert_equal 2, calls
        executions = Execution.where(business_operation_id: @business_operation_id).includes(:attempts)
        assert_equal 2, executions.size
        assert_equal [ 1, 1 ], executions.map { |record| record.attempts.size }
        assert_equal 1, executions.pluck(:trace_id).uniq.size
      end

      test "a timeout leaves delivery and costs uncertain" do
        with_response { raise Faraday::TimeoutError, PRIVATE_TEXT }
        error = assert_raises(Errors::InvocationFailed) { run_agent }
        assert_equal "timeout", error.message
        assert_nil error.cause
        assert_equal %w[failed unknown timeout], execution.attempts.sole.values_at(:status, :delivery, :failure_kind)
        assert_nil execution.attempts.sole.cost_usd
      end

      test "a malformed judgment can still have reported tokens" do
        with_response { [ 200, judgment_reply(type: "choice") ] }
        assert_raises(Errors::InvocationFailed) { run_judge }

        assert_equal "failed", execution.status
        attempt = execution.attempts.sole
        assert_equal [ "failed", "responded", 24 ], attempt.values_at(:status, :delivery, :input_tokens)
      end

      test "pre-dispatch execution persistence failure stops dispatch" do
        with_response { flunk "dispatched after execution persistence failure" }
        Execution.define_singleton_method(:create!) { |**| raise ActiveRecord::ConnectionNotEstablished }
        assert_raises(Errors::ExecutionUnavailable) { run_agent }
        assert_no_history
      ensure
        Execution.singleton_class.remove_method(:create!)
      end

      test "failure to persist an attempt stops provider dispatch" do
        reject_insert = -> { raise ActiveRecord::ConnectionNotEstablished }
        ExecutionAttempt.set_callback(:create, :before, reject_insert)
        with_response { flunk "dispatched before the attempt was persisted" }

        assert_raises(Errors::ExecutionUnavailable) { run_agent(retries: 1) }
        assert_equal "running", execution.status
        assert_empty execution.attempts
      ensure
        ExecutionAttempt.skip_callback(:create, :before, reject_insert)
      end

      test "post-dispatch accounting failure preserves pending history and prevents retry or fallback" do
        calls = 0
        with_response do
          calls += 1
          [ 200, chat_reply ]
        end
        failure = Module.new do
          define_method(:observe!) do |**attributes|
            raise ActiveRecord::ConnectionNotEstablished if Thread.current[:glutton_fail_attempt_observation]

            super(**attributes)
          end
        end
        ExecutionAttempt.prepend(failure)
        Thread.current[:glutton_fail_attempt_observation] = true

        assert_raises(Errors::ExecutionUnavailable) do
          run_agent(retries: 1) { |agent| agent.with_fallbacks("gpt-4.1-nano", on: [ StandardError ]) }
        end
        assert_equal 1, calls
        assert_equal "running", execution.status
        assert_equal "pending", execution.attempts.sole.status
      ensure
        Thread.current[:glutton_fail_attempt_observation] = nil
        failure&.remove_method(:observe!)
      end

      test "interruption after dispatch leaves its identity available for reconciliation" do
        with_response { throw :interrupted_invocation }
        catch(:interrupted_invocation) { run_agent }
        assert_equal "running", execution.status
        assert_nil execution.completed_at
        assert_equal 1, execution.attempts.size
      end

      test "deleting the account in flight removes all history and prevents recreation" do
        with_response do
          assert_equal 1, ExecutionContent.where(execution:).count
          @owner.destroy_with_activity!
          [ 200, chat_reply ]
        end
        assert_raises(Errors::ExecutionUnavailable) { run_agent(capture_input: { "text" => PRIVATE_TEXT }) }
        assert_no_history
        assert_raises(Errors::ExecutionUnavailable) { run_agent }
        assert_no_history
      end

      test "replay deletes restored technical records via the same account cascade" do
        account = Identity::UserRegistered.create!(email_address: "foundation-ai-test@example.com",
          password: "test passphrase", password_confirmation: "test passphrase", email_confirmed_at: Time.current)
        @owner.destroy_with_activity!
        @owner = account
        with_response { [ 200, judgment_reply ] }
        run_judge(capture_input: { "message" => PRIVATE_TEXT })
        id = execution.id
        log = Struct.new(:account_ids).new([ account.deletion_replay_id ])

        assert_equal 1, Identity::AccountAdministration::ReplayAccountDeletions.new(deletion_log: log).call
        assert_equal 0, Identity::AccountAdministration::ReplayAccountDeletions.new(deletion_log: log).call
        assert_no_history
        assert_empty ExecutionAttempt.where(execution_id: id)
        assert_empty ExecutionContent.where(execution_id: id)
      end

      test "duplicate observations cannot change an accounted attempt" do
        with_response { [ 200, chat_reply ] }
        run_agent
        attempt = execution.attempts.sole
        completion = attempt.completed_at
        attempt.observe!(status: "succeeded", delivery: "responded", failure_kind: nil,
          tokens: RubyLLM::Tokens.new(input: 900), cost: 1, cost_source: "reported")

        assert_equal completion, attempt.reload.completed_at
        assert_equal 15, attempt.input_tokens
        assert_equal 1, execution.attempts.count
      end

      test "independent job threads cannot share invocation identity or totals" do
        arrived = Queue.new
        release = Queue.new
        business_operation_ids = Array.new(2) { SecureRandom.uuid }
        threads = business_operation_ids.map.with_index do |business_operation_id, index|
          Thread.new do
            Rails.application.executor.wrap do
              with_response do
                arrived << execution_for(business_operation_id).id
                release.pop
                [ 200, chat_reply.merge(usage: { prompt_tokens: 15 + index, completion_tokens: 4 }) ]
              end
              context(business_operation_id:).run { Summarize.new(context: llm).ask(PRIVATE_TEXT) }
            end
          end
        end
        Timeout.timeout(10) do
          assert_equal 2, Array.new(2) { arrived.pop }.uniq.size
          2.times { release << true }
          threads.each(&:value)
        end
        assert_equal [ 15, 16 ], business_operation_ids.map { |id| execution_for(id).attempts.sole.input_tokens }
      ensure
        threads&.each { |thread| thread.kill.join if thread.alive? }
        Execution.where(business_operation_id: business_operation_ids).delete_all
      end

      test "available processing continues when the application exporter reports failure" do
        exporter = Class.new(OpenTelemetry::SDK::Trace::Export::InMemorySpanExporter) do
          def export(_spans, timeout: nil)
            OpenTelemetry::SDK::Trace::Export::FAILURE
          end
        end.new
        @provider.add_span_processor(OpenTelemetry::SDK::Trace::Export::BatchSpanProcessor.new(exporter))
        with_response { [ 200, chat_reply ] }
        run_agent
        @provider.force_flush(timeout: 1)
        assert_equal "succeeded", execution.status
        assert_equal 1, execution.attempts.count
      end

      test "capture and provider failure leave private strings out of Rails logs and execution metadata" do
        output = StringIO.new
        logger = ActiveSupport::Logger.new(output)
        Rails.logger.broadcast_to(logger)
        with_response { [ 200, judgment_reply ] }
        run_judge(capture_input: { "message" => PRIVATE_TEXT })
        with_response { [ 400, { error: { message: PRIVATE_TEXT } } ] }
        assert_raises(Errors::InvocationFailed) { run_agent }

        refute_includes output.string, PRIVATE_TEXT
        executions = Execution.where(business_operation_id: @business_operation_id)
        refute_includes executions.map { |record| [ record.attributes, record.attempts.map(&:attributes) ] }.inspect, PRIVATE_TEXT
        refute_includes @exporter.finished_spans.map { |span| [ span.name, span.attributes, span.events ] }.inspect, PRIVATE_TEXT
      ensure
        Rails.logger.stop_broadcasting_to(logger) if logger
      end

      private

      def llm(retries: 0)
        RubyLLM.context do |configuration|
          Configuration.apply(configuration, env: { "OPENAI_API_KEY" => "fake-openai", "TYPESAFE_API_KEY" => "fake-typesafe" })
          configuration.faraday_adapter = StubAdapter
          configuration.max_retries = retries
          configuration.retry_interval = 0
        end
      end

      def run_agent(retries: 0, capture_input: nil)
        context(capture_input:).run do
          agent = Summarize.new(context: llm(retries:))
          yield agent if block_given?
          agent.ask(PRIVATE_TEXT)
        end
      end

      def run_judge(capture_input: nil)
        context(specialist: CheckSignal, specialist_operation: "verify_signal", capture_input:).run do
          CheckSignal.judge({ "message" => PRIVATE_TEXT }, questions: signal_questions, context: llm)
        end
      end

      def signal_questions
        { signal_a: { type: :probability, instructions: "Is signal A present?" } }
      end

      def context(specialist: Summarize, specialist_operation: "summarize", capture_input: nil, business_operation_id: @business_operation_id)
        ExecutionContext.new(user: @owner, business_operation_id:, specialist:, specialist_operation:,
          capture_content: capture_input.present?, capture_input:)
      end

      def execution
        execution_for(@business_operation_id)
      end

      def execution_for(business_operation_id)
        Execution.where(business_operation_id:).sole
      end

      def with_response(default = nil, &block)
        Thread.current.thread_variable_set(:glutton_ai_test_responder, block || default)
      end

      def assert_no_history
        assert_empty Execution.where(business_operation_id: @business_operation_id)
      end

      def chat_reply(model: CHAT_MODEL, message: { role: "assistant", content: { summary: PRIVATE_TEXT }.to_json }, finish: "stop")
        { id: "chat_synthetic", model:, choices: [ { index: 0, message:, finish_reason: finish } ],
          usage: { prompt_tokens: 15, completion_tokens: 4, total_tokens: 19 } }
      end

      def judgment_reply(type: "noul")
        { model: JUDGE_MODEL, answers: { signal_a: (type == "noul" ? { type:, noul: 0.82 } : { type: }) }, usage: { input_tokens: 24, output_tokens: 1 } }
      end
    end
  end
end
