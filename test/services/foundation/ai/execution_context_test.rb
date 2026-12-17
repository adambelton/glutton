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
        @operation_id = SecureRandom.uuid
        @previous_provider = OpenTelemetry.tracer_provider
        @provider = OpenTelemetry::SDK::Trace::TracerProvider.new
        OpenTelemetry.tracer_provider = @provider
        @exporter = OpenTelemetry::SDK::Trace::Export::InMemorySpanExporter.new
        @provider.add_span_processor(OpenTelemetry::SDK::Trace::Export::SimpleSpanProcessor.new(@exporter))
      end

      teardown do
        with_response(nil)
        Execution.where(operation_id: @operation_id).delete_all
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
        assert_equal [ 15, 4, "estimated" ], execution.attempts.sole.values_at(:input_tokens, :output_tokens, :cost_source)
        assert_operator execution.attempts.sole.cost_usd, :>, 0
        assert_equal %w[req_example chatcmpl-example], execution.attempts.sole.values_at(:provider_request_id, :provider_response_id)
        assert_nil ExecutionContent.find_by(execution:)
        spans = @exporter.finished_spans
        chat = spans.select { |span| span.name.start_with?("chat ") }.sole
        assert_equal execution.id, chat.attributes["glutton.ai.execution.id"]
        assert_equal @operation_id, chat.attributes["glutton.ai.operation.id"]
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
        assert_nil execution.attempts.sole.cost_usd
        assert_nil execution.attempts.sole.cost_source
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
        assert_empty execution.attempts

        ApplicationRecord.transaction do
          assert_raises(Errors::ExecutionUnavailable) { context.run { flunk "dispatched inside a transaction" } }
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
        assert_equal CHAT_MODEL, execution.requested_model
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
        executions = Execution.where(operation_id: @operation_id).includes(:attempts)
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
        operation_ids = Array.new(2) { SecureRandom.uuid }
        threads = operation_ids.map.with_index do |operation_id, index|
          Thread.new do
            Rails.application.executor.wrap do
              with_response do
                arrived << execution_for(operation_id).id
                release.pop
                [ 200, chat_reply.merge(usage: { prompt_tokens: 15 + index, completion_tokens: 4 }) ]
              end
              context(operation_id:).run { Summarize.new(context: llm).ask(PRIVATE_TEXT) }
            end
          end
        end
        Timeout.timeout(10) do
          assert_equal 2, Array.new(2) { arrived.pop }.uniq.size
          2.times { release << true }
          threads.each(&:value)
        end
        assert_equal [ 15, 16 ], operation_ids.map { |id| execution_for(id).attempts.sole.input_tokens }
      ensure
        threads&.each { |thread| thread.kill.join if thread.alive? }
        Execution.where(operation_id: operation_ids).delete_all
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
        executions = Execution.where(operation_id: @operation_id)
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
        context(provider: "typesafe", model: JUDGE_MODEL, capture_input:).run do
          questions = %i[signal_a].index_with { { type: :probability, instructions: "Is signal A present?" } }
          CheckSignal.judge({ "message" => PRIVATE_TEXT }, questions:, context: llm)
        end
      end

      def context(provider: "openai", model: CHAT_MODEL, capture_input: nil, operation_id: @operation_id)
        ExecutionContext.new(user: @owner, operation_id:, specialist: "Synthetic",
          operation: "verify", provider:, model:, capture_content: capture_input.present?, capture_input:)
      end

      def execution
        execution_for(@operation_id)
      end

      def execution_for(operation_id)
        Execution.where(operation_id:).sole
      end

      def with_response(default = nil, &block)
        Thread.current.thread_variable_set(:glutton_ai_test_responder, block || default)
      end

      def assert_no_history
        assert_empty Execution.where(operation_id: @operation_id)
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
