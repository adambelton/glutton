require "test_helper"
require Rails.root.join("test/support/taste_profile_transport_stub")

class Ratings::ProfileSynthesisExecutionTest < ActiveSupport::TestCase
  include TasteProfileTransportStub

  self.use_transactional_tests = false

  setup do
    @legacy = JSON.parse(file_fixture("profile_legacy_requests.json").read)
    @owner = Identity::UserGuest.create!
    @ratings = [
      add_profile_evidence(@owner, notes: "L’effroi grew with each silence."),
      add_profile_evidence(@owner, notes: "The silence kept me on edge.")
    ]
    @film_ids = @ratings.map { |rating| rating.rating_film.film_id }
  end

  teardown do
    Identity::User.find_by(id: @owner.id)&.destroy_with_activity!
    @film_ids.each { |id| Registry::Film.find_by(id:)&.destroy! }
  end

  test "the native wire request matches the legacy envelope and retains raw totals separately from attempt usage" do
    output = empty_response(model: "gpt-4.1-mini")
    output["usage"].merge!("input_tokens_details" => { "cached_tokens" => 5 },
      "output_tokens_details" => { "reasoning_tokens" => 2 })
    output["output"].first["content"] = [
      { "type" => "output_text", "text" => '{"profile":"",' },
      { "type" => "output_text", "text" => '"conclusions":[],"summary":""}' }
    ]
    request = nil
    revision = refresh_with_profile_transport(user_id: @owner.id, responder: lambda do |http, url, connection|
      assert_equal "/v1/responses", url.path
      assert_equal [ 5, 60, 60, 0 ], [ connection.open_timeout, connection.read_timeout, connection.write_timeout, connection.max_retries ]
      assert_equal "Bearer synthetic-profile-key", http["Authorization"]
      request = JSON.parse(http.body)
      assert_equal legacy_request, request
      visible = Thread.new do
        Foundation::AI::Execution.with_connection do
          Foundation::AI::Execution.where(user_id: @owner.id).sole.attempts.sole.status
        end
      end.value
      assert_equal "pending", visible
      [ 200, output ]
    end)
    assert_empty revision.profile
    assert_equal request, revision.taste_profile_synthesis.input.sole.fetch("request")
    saved = revision.taste_profile_synthesis.output
    assert_equal({ "input" => 12, "output" => 4 }, saved.dig("synthesis", "usage"))
    assert_equal "gpt-4.1-mini", saved.dig("synthesis", "model")
    assert_equal({ "requested_model" => request.fetch("model"), "effort" => request.dig("reasoning", "effort"),
      "max_output_tokens" => request.fetch("max_output_tokens"), "maximum_request_bytes" => 4_000_000 },
      saved.dig("synthesis", "settings"))
    assert_equal execution.business_operation_id, saved.fetch("business_operation_id")
    assert_equal 1, Foundation::AI::Execution.where(user: @owner).count
    assert_equal "succeeded", execution.status
    attempt = execution.attempts.sole
    assert_equal [ "responded", "succeeded", 7, 4, 5, 2, "estimated" ],
      attempt.values_at(:delivery, :status, :input_tokens, :output_tokens, :cache_read_tokens, :reasoning_tokens, :cost_source)
    assert_equal [ "req_profile-fixture", "resp_profile-fixture" ], attempt.values_at(:provider_request_id, :provider_response_id)
    assert_equal BigDecimal("0.0000097"), attempt.cost_usd
    assert_nil Foundation::AI::ExecutionContent.find_by(execution:)
  end

  test "the incremental wire request matches the legacy capture including prior support and edits" do
    profile = "Silence can build tension."
    conclusion = { "anchor" => profile, "claim" => profile, "explanation" => "Both notes connect quiet to dread.",
      "citations" => @ratings.map { |rating| { "rating_id" => rating.id, "quote" => rating.notes } } }
    initial = profile_response("model" => "gpt-6.1-terra", "usage" => { "input" => 12, "output" => 4 },
      "profile" => profile, "summary" => "You enjoy silence.", "conclusions" => [ conclusion ])
    first_revision = refresh_with_profile_transport(user_id: @owner.id, responder: ->(*) { [ 200, initial ] })

    second = @ratings.last
    edited = second.rating_film.revise_rating!(previous_rating_id: second.id, value: second.value,
      notes: "The extended quiet made the dread build.")
    replacement = refresh_with_profile_transport(user_id: @owner.id, responder: lambda do |http, *|
      expected_input = remap_legacy_input(@legacy.fetch("incremental_input"), revised_rating_id: edited.id)
      assert_equal @legacy.fetch("request").merge("input" => expected_input), JSON.parse(http.body)
      [ 200, empty_response ]
    end)
    assert_equal first_revision.id, replacement.taste_profile_synthesis.output.dig("synthesis", "basis", "previous_profile_revision_id")
  end

  test "Responses scopes keep schemas, payloads and usage with their own invocation" do
    request_class = Foundation::AI::OpenAIResponsesRequest
    outer = request_class.new(schema: Ratings::TasteProfiling::GenerateTasteProfile::SCHEMA)
    nested_schema = { "type" => "object", "properties" => { "marker" => { "type" => "string" } }, "required" => [ "marker" ] }
    inner = request_class.new(schema: nested_schema)
    rejected = request_class.new(schema: nested_schema)
    specialist = Ratings::TasteProfiling::TasteProfileSpecialist
    new_chat = -> { specialist.new(context: specialist.context).chat }
    unscoped = -> do
      with_profile_transport(->(*) { [ 200, with_text("Independent native response") ] }) do
        assert_equal "Independent native response", new_chat.call.ask_later("Independent input").generate.content
      end
    end

    with_profile_transport(lambda do |http, *|
      assert_equal "Outer input", JSON.parse(http.body).fetch("input")
      Fiber.new(&unscoped).resume
      Thread.new(&unscoped).value
      assert_nil outer.request
      with_profile_transport(->(*) { [ 200, with_text('{"marker":"inner"}').merge("usage" => { "input_tokens" => 9, "output_tokens" => 3 }) ] }) do
        inner.generate(chat: new_chat.call, input: "Inner input")
      end
      with_profile_transport(->(*) { [ 200, empty_response ] }) do
        assert_raises(RubyLLM::Error) { rejected.generate(chat: new_chat.call, input: "Rejected input") }
      end
      [ 200, empty_response ]
    end) do
      outer.generate(chat: new_chat.call, input: "Outer input")
    end
    unscoped.call

    assert_equal "Outer input", outer.request.fetch("input")
    assert_equal({ "profile" => "", "summary" => "", "conclusions" => [] }, outer.result)
    assert_equal({ "input" => 12, "output" => 4 }, outer.raw_token_totals)
    assert_equal "Inner input", inner.request.fetch("input")
    assert_equal({ "marker" => "inner" }, inner.result)
    assert_equal({ "input" => 9, "output" => 3 }, inner.raw_token_totals)
    assert_equal "Rejected input", rejected.request.fetch("input")
    assert_nil rejected.result
    assert_nil rejected.raw_token_totals
  end

  test "a returned model without a verified price retains usage and publication with unknown cost" do
    [ "gpt-6.1-terra-2026-10-26", "unknown-provider-model" ].each do |model|
      revision = refresh_with_profile_transport(user_id: @owner.id, responder: ->(*) { [ 200, empty_response(model:) ] })
      assert_equal model, revision.taste_profile_synthesis.output.dig("synthesis", "model")
      assert_equal [ 12, 4, nil, nil ], execution.attempts.sole.values_at(:input_tokens, :output_tokens, :cost_usd, :cost_source)

      first = @ratings.first
      @ratings[0] = first.rating_film.revise_rating!(previous_rating_id: first.id, value: first.value, notes: "A later observation for #{model}.")
    end
  end

  test "responses that fail technical validation retain responded delivery and usable usage" do
    refusal = { "type" => "refusal", "refusal" => "private response content" }
    cases = {
      "refusal" => empty_response.merge("output" => [ { "type" => "message", "content" => [ refusal ] } ]),
      "mixed refusal" => with_text('{"profile":"","summary":"","conclusions":[]}', refusal),
      "incomplete" => empty_response.merge("status" => "incomplete"),
      "missing status" => empty_response.except("status"),
      "malformed JSON" => with_text("{"),
      "invalid schema" => with_text('{"profile":"","summary":"","conclusions":[{}]}'),
      "additional property" => with_text('{"profile":"","summary":"","conclusions":[],"extra":true}'),
      "invalid usage" => empty_response.merge("usage" => { "input_tokens" => "12", "output_tokens" => 4 }),
      "missing usage" => empty_response.except("usage"),
      "blank model" => empty_response(model: " ")
    }
    cases.each do |scenario, body|
      error = assert_raises(Ratings::Errors::TasteProfileRefreshFailed, scenario) do
        refresh_with_profile_transport(user_id: @owner.id, responder: ->(*) { [ 200, body ] })
      end
      assert_equal :invalid_response, error.reason, scenario
      assert_nil error.cause
      attempt = execution.attempts.sole
      assert_equal [ "failed", "responded", "invalid_response" ], attempt.values_at(:status, :delivery, :failure_kind), scenario
      assert_equal "failed", execution.status
      raw = body["usage"] || {}
      assert_equal [ raw["input_tokens"].is_a?(Integer) ? raw["input_tokens"] : nil, raw["output_tokens"] ],
        attempt.values_at(:input_tokens, :output_tokens), scenario
      assert_nil attempt.cost_usd unless raw.values_at("input_tokens", "output_tokens").all?(Integer)
    end
    assert_empty Ratings::TasteProfile.where(user: @owner)
  end

  test "complete usage with cache reads and writes uses the native billing breakdown" do
    body = empty_response
    body.fetch("usage").merge!("total_tokens" => 16,
      "input_tokens_details" => { "cached_tokens" => 5, "cache_write_tokens" => 2 },
      "output_tokens_details" => { "reasoning_tokens" => 2 })
    revision = refresh_with_profile_transport(user_id: @owner.id, responder: ->(*) { [ 200, body ] })

    assert_equal "succeeded", execution.status
    attempt = execution.attempts.sole
    assert_equal [ "succeeded", "responded", 5, 4, 5, 2, 2, "estimated" ],
      attempt.values_at(:status, :delivery, :input_tokens, :output_tokens, :cache_read_tokens, :cache_write_tokens, :reasoning_tokens, :cost_source)
    assert_equal BigDecimal("0.00002775"), attempt.cost_usd
    assert_equal({ "input" => 12, "output" => 4 }, revision.taste_profile_synthesis.output.dig("synthesis", "usage"))
  end

  test "invalid detailed usage fails technically and cannot become a priced allocation" do
    cases = [
      [ { "input_tokens_details" => { "cached_tokens" => -1 } }, [ nil, 4, nil, nil, nil ] ],
      [ { "input_tokens_details" => { "cached_tokens" => 1.5 } }, [ nil, 4, nil, nil, nil ] ],
      [ { "input_tokens_details" => [] }, [ nil, 4, nil, nil, nil ] ],
      [ { "input_tokens_details" => nil }, [ nil, 4, nil, nil, nil ] ],
      [ { "input_tokens_details" => { "cache_write_tokens" => 1 } }, [ nil, 4, nil, nil, nil ] ],
      [ { "input_tokens_details" => { "cached_tokens" => 6, "cache_write_tokens" => 7 } }, [ nil, 4, nil, nil, nil ] ],
      [ { "prompt_tokens_details" => { "cached_tokens" => 13 } }, [ nil, 4, nil, nil, nil ] ],
      [ { "input_tokens_details" => { "cached_tokens" => 2 }, "prompt_tokens_details" => { "cached_tokens" => 3 } }, [ nil, 4, nil, nil, nil ] ],
      [ { "input_tokens_details" => { "cached_tokens" => 1, "cache_write_tokens" => "2" } }, [ nil, 4, nil, nil, nil ] ],
      [ { "output_tokens_details" => { "reasoning_tokens" => 5 } }, [ 12, 4, nil, nil, nil ] ],
      [ { "output_tokens_details" => { "reasoning_tokens" => -1 } }, [ 12, 4, nil, nil, nil ] ],
      [ { "output_tokens_details" => { "reasoning_tokens" => "1" } }, [ 12, 4, nil, nil, nil ] ],
      [ { "output_tokens_details" => false }, [ 12, 4, nil, nil, nil ] ],
      [ { "total_tokens" => 15 }, [ 12, 4, nil, nil, nil ] ],
      [ { "input_tokens" => -1 }, [ nil, 4, nil, nil, nil ] ]
    ]
    cases.each do |fields, expected|
      body = empty_response
      body.fetch("usage").merge!(fields)
      error = assert_raises(Ratings::Errors::TasteProfileRefreshFailed) do
        refresh_with_profile_transport(user_id: @owner.id, responder: ->(*) { [ 200, body ] })
      end
      assert_equal :invalid_response, error.reason
      assert_equal [ "failed", "invalid_response" ], execution.values_at(:status, :failure_kind)

      attempt = execution.attempts.sole
      assert_equal [ "failed", "responded", "invalid_response" ], attempt.values_at(:status, :delivery, :failure_kind)
      assert_equal expected, attempt.values_at(:input_tokens, :output_tokens, :cache_read_tokens, :cache_write_tokens, :reasoning_tokens), fields.inspect
      assert_nil attempt.cost_usd
      assert_nil attempt.cost_source
    end
    assert_empty Ratings::TasteProfile.where(user: @owner)
  end

  test "a legacy v2 synthesis remains compatible without an execution link" do
    profile = Ratings::TasteProfile.create!(user: @owner)
    evidence = @ratings.map do |rating|
      film = rating.rating_film.film
      { "rating_id" => rating.id, "film_id" => film.id, "film_title" => film.title,
        "film_release_date" => nil, "text" => rating.notes }
    end
    generator = Ratings::TasteProfiling::GenerateTasteProfile
    generation = Struct.new(:result, :input).new(
      { "evidence" => evidence, "profile" => "", "summary" => "", "annotations" => [], "trace_id" => nil,
        "synthesis" => { "provider" => "openai", "model" => "gpt-6.1-terra", "usage" => { "input" => 12, "output" => 4 },
          "prompt" => generator.prompt } },
      [ { "phase" => "synthesize-taste-profile", "request" => legacy_request } ])
    synthesis = Ratings::TasteProfileSynthesis.record!(taste_profile: profile, generation:)
    revision = profile.publish_revision!(synthesis:)

    refute revision.synthesis_policy_outdated?(generator.prompt)
    assert_no_difference "Foundation::AI::Execution.count" do
      assert_equal revision, Ratings::TasteProfiling::RefreshTasteProfile.call(user_id: @owner.id)
    end

    second = @ratings.last
    second.rating_film.revise_rating!(previous_rating_id: second.id, value: second.value, notes: nil)
    assert_no_difference "Foundation::AI::Execution.count" do
      cleared = Ratings::TasteProfiling::RefreshTasteProfile.call(user_id: @owner.id)
      refute_equal revision, cleared
      assert_empty cleared.profile
      assert_nil cleared.taste_profile_synthesis.output["synthesis"]
    end
  end

  test "missing credentials are rejected without an attempt" do
    context = Ratings::TasteProfiling::TasteProfileSpecialist.context
    context.config.openai_api_key = nil
    error = assert_raises(Ratings::Errors::TasteProfileRefreshFailed) do
      Ratings::TasteProfiling::RefreshTasteProfile.call(user_id: @owner.id, context:)
    end
    assert_equal :provider_failure, error.reason
    assert_equal [ "rejected", "preflight" ], execution.values_at(:status, :failure_kind)
    assert_empty execution.attempts
  end

  test "a transport timeout fails once with unknown delivery and usage" do
    calls = 0
    error = assert_raises(Ratings::Errors::TasteProfileRefreshFailed) do
      refresh_with_profile_transport(user_id: @owner.id, responder: lambda do |*|
        calls += 1
        raise Net::ReadTimeout
      end)
    end
    assert_equal :provider_failure, error.reason
    assert_equal 1, calls
    assert_equal [ "failed", "timeout" ], execution.values_at(:status, :failure_kind)
    assert_equal [ "failed", "unknown", "timeout", nil, nil, nil ],
      execution.attempts.sole.values_at(:status, :delivery, :failure_kind, :input_tokens, :output_tokens, :cost_usd)
  end

  test "HTTP errors retain native failure classification and redirects cannot complete" do
    { 302 => "provider_error", 401 => "provider_error", 429 => "rate_limit", 503 => "provider_error" }.each do |status, failure_kind|
      calls = 0
      error = assert_raises(Ratings::Errors::TasteProfileRefreshFailed) do
        refresh_with_profile_transport(user_id: @owner.id, responder: lambda do |*|
          calls += 1
          [ status, { "error" => { "message" => "private provider failure" } } ]
        end)
      end
      assert_equal :provider_failure, error.reason
      assert_nil error.cause
      assert_equal 1, calls
      assert_equal [ "failed", failure_kind ], execution.values_at(:status, :failure_kind)
      assert_equal [ "failed", "responded", failure_kind, nil, nil, nil ],
        execution.attempts.sole.values_at(:status, :delivery, :failure_kind, :input_tokens, :output_tokens, :cost_usd)
    end
    assert_empty Ratings::TasteProfile.where(user: @owner)
  end

  test "malformed HTTP 200 JSON is a responded technical failure" do
    error = assert_raises(Ratings::Errors::TasteProfileRefreshFailed) do
      refresh_with_profile_transport(user_id: @owner.id, responder: ->(*) { [ 200, '{"output":' ] })
    end
    assert_equal :invalid_response, error.reason
    assert_equal [ "failed", "invalid_response" ], execution.values_at(:status, :failure_kind)
    assert_equal [ "failed", "responded", "invalid_response", nil, nil ],
      execution.attempts.sole.values_at(:status, :delivery, :failure_kind, :input_tokens, :output_tokens)
  end

  test "unexpected tool calls and continuation cannot trigger another synthesis round" do
    tool = { "type" => "function_call", "name" => "unexpected_tool", "call_id" => "call_fixture", "arguments" => "{}" }
    payloads = [
      empty_response.tap { |body| body.fetch("output") << tool },
      empty_response.merge("status" => "in_progress")
    ]
    payloads.each do |body|
      calls = 0
      assert_difference "Foundation::AI::Execution.count", 1 do
        error = assert_raises(Ratings::Errors::TasteProfileRefreshFailed) do
          refresh_with_profile_transport(user_id: @owner.id, responder: lambda do |*|
            calls += 1
            [ 200, body ]
          end)
        end
        assert_equal :invalid_response, error.reason
      end
      assert_equal 1, calls
      assert_equal [ "failed", "invalid_response" ], execution.values_at(:status, :failure_kind)
      assert_equal [ "failed", "responded", "invalid_response", 12, 4 ],
        execution.attempts.sole.values_at(:status, :delivery, :failure_kind, :input_tokens, :output_tokens)
    end
    assert_empty Ratings::TasteProfile.where(user: @owner)
  end

  test "the elapsed transport deadline interrupts a request even without a socket timeout" do
    calls = 0
    adapter = Foundation::AI::OpenAIResponsesRequest::Adapter
    stub_const(adapter, :REQUEST_TIMEOUT_SECONDS, 0.1) do
      error = assert_raises(Ratings::Errors::TasteProfileRefreshFailed) do
        refresh_with_profile_transport(user_id: @owner.id, responder: lambda do |*|
          calls += 1
          sleep 1
          flunk "Elapsed timeout did not interrupt the response"
        end)
      end
      assert_equal :provider_failure, error.reason
    end
    assert_equal 1, calls
    assert_equal [ "failed", "unknown", "timeout" ], execution.attempts.sole.values_at(:status, :delivery, :failure_kind)
  end

  test "a citation rejection and a technical rejection have distinct operation outcomes" do
    previous_tracer = ActivityMonitoring.operation_tracer
    exporter = OpenTelemetry::SDK::Trace::Export::InMemorySpanExporter.new
    provider = OpenTelemetry::SDK::Trace::TracerProvider.new
    provider.add_span_processor(OpenTelemetry::SDK::Trace::Export::SimpleSpanProcessor.new(exporter))
    ActivityMonitoring.operation_tracer = provider.tracer(ActivityMonitoring::Scopes::OPERATIONS)

    body = with_text(JSON.generate(profile: "Example claim.", summary: "Example summary.",
      conclusions: [ { anchor: "Example claim.", claim: "Example", explanation: "Example",
        citations: [ { rating_id: @ratings.first.id, quote: "Missing quotation" } ] } ]))
    error = assert_raises(Ratings::Errors::TasteProfileRefreshFailed) do
      refresh_with_profile_transport(user_id: @owner.id, responder: ->(*) { [ 200, body ] })
    end
    assert_equal :invalid_response, error.reason
    assert error.domain_rejection?
    assert_equal "succeeded", execution.status
    assert_equal "succeeded", execution.attempts.sole.status

    error = assert_raises(Ratings::Errors::TasteProfileRefreshFailed) do
      refresh_with_profile_transport(user_id: @owner.id, responder: ->(*) { [ 200, body.merge("status" => "incomplete") ] })
    end
    assert_equal :invalid_response, error.reason
    refute error.domain_rejection?
    assert_equal "failed", execution.status
    rejected, failed = exporter.finished_spans.select { |span| span.name == "refresh taste profile" }
    assert_equal "rejected", rejected.attributes.fetch(ActivityMonitoring::Attributes::OUTCOME)
    assert_equal OpenTelemetry::Trace::Status::UNSET, rejected.status.code
    assert_equal OpenTelemetry::Trace::Status::ERROR, failed.status.code
    refute failed.attributes.key?(ActivityMonitoring::Attributes::OUTCOME)
    refute_includes exporter.finished_spans.map(&:attributes).inspect, "Missing quotation"
    assert_empty Ratings::TasteProfile.where(user: @owner)
  ensure
    ActivityMonitoring.operation_tracer = previous_tracer
    provider&.shutdown
  end

  test "a failed publication rolls back the domain proposal while leaving the native execution committed" do
    failure = -> { raise ActiveRecord::StatementInvalid, "injected publication failure" }
    Ratings::TasteProfileRevision.set_callback(:create, :after, failure)
    assert_raises(ActiveRecord::StatementInvalid) do
      refresh_with_profile_transport(user_id: @owner.id, responder: ->(*) { [ 200, empty_response ] })
    end

    assert_equal "succeeded", execution.status
    assert_equal "succeeded", execution.attempts.sole.status
    refute Ratings::TasteProfile.exists?(user: @owner)
    refute Ratings::RatingQualityReassessmentRequest.exists?(user: @owner)
  ensure
    Ratings::TasteProfileRevision.skip_callback(:create, :after, failure, raise: false)
  end

  test "failure to persist the attempt prevents profile provider dispatch" do
    attempts = Foundation::AI::ExecutionAttempt
    attempts.set_callback(:create, :before, failure = -> { raise ActiveRecord::ConnectionNotEstablished })
    assert_raises(Foundation::Errors::ExecutionUnavailable) do
      refresh_with_profile_transport(user_id: @owner.id, responder: ->(*) { flunk "Unaccounted request reached transport" })
    end
    assert_empty execution.attempts
    refute Ratings::TasteProfile.exists?(user: @owner)
  ensure
    attempts.skip_callback(:create, :before, failure, raise: false)
  end

  test "registered account deletion replay also removes its synthesis and execution provenance" do
    password = "a long test passphrase"
    account = Identity::UserRegistered.create!(email_address: "profile-erasure@example.test", password:,
      password_confirmation: password, email_confirmed_at: Time.current)
    @film_ids.concat(Array.new(2) { add_profile_evidence(account).rating_film.film_id })
    revision = refresh_with_profile_transport(user_id: account.id, responder: ->(*) { [ 200, empty_response ] })
    execution = Foundation::AI::Execution.where(user: account).sole
    log = Struct.new(:account_ids).new([ account.deletion_replay_id ])

    assert_equal 1, Identity::AccountAdministration::ReplayAccountDeletions.new(deletion_log: log).call
    refute Ratings::TasteProfileSynthesis.exists?(revision.taste_profile_synthesis_id)
    refute Ratings::TasteProfileRevision.exists?(revision.id)
    refute Foundation::AI::Execution.exists?(execution.id)
    refute Foundation::AI::ExecutionAttempt.exists?(execution_id: execution.id)
  ensure
    Identity::User.find_by(id: account.id)&.destroy_with_activity! if account.present?
  end

  test "deleting a viewer during the native call removes execution history and prevents publication" do
    execution_id = nil
    assert_raises(Foundation::Errors::ExecutionUnavailable) do
      refresh_with_profile_transport(user_id: @owner.id, responder: lambda do |*|
        execution_id = execution.id
        @owner.destroy_with_activity!
        [ 200, empty_response ]
      end)
    end
    refute Foundation::AI::Execution.exists?(execution_id)
    refute Foundation::AI::ExecutionAttempt.exists?(execution_id:)
    refute Ratings::TasteProfile.exists?(user: @owner)
  end

  private

  def execution
    Foundation::AI::Execution.where(user: @owner).order(:started_at, :id).last!
  end

  def empty_response(model: "gpt-6.1-terra")
    profile_response("model" => model, "usage" => { "input" => 12, "output" => 4 },
      "profile" => "", "summary" => "", "conclusions" => [])
  end

  def with_text(text, *parts)
    empty_response.merge("output" => [ { "type" => "message",
      "content" => [ { "type" => "output_text", "text" => text }, *parts ] } ])
  end

  def legacy_request
    captured = @legacy.fetch("request")
    captured.merge("input" => remap_legacy_input(captured.fetch("input")))
  end

  def remap_legacy_input(captured, revised_rating_id: nil)
    ids = { 101 => @film_ids.first, 102 => @film_ids.last, 201 => @ratings.first.id,
      202 => @ratings.last.id, 203 => revised_rating_id }
    # The fixture uses fixed synthetic IDs. Replace only the encoded ID values,
    # retaining the exact key order, UTF-8, and whitespace from the SDK capture.
    captured.gsub(/("(?:film_id|\w*rating_id)":)(\d+)/) do
      "#{Regexp.last_match(1)}#{ids.fetch(Regexp.last_match(2).to_i)}"
    end
  end
end
