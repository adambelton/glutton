require "test_helper"
require_relative "../../../support/quality_assessment_sources"

class Registry::FilmQualityJudgeCompatibilityTest < ActiveSupport::TestCase
  include QualityAssessmentSources

  setup do
    @legacy = JSON.parse(file_fixture("registry_legacy_judgment.json").read)
  end

  test "native wire bytes and attribution match the captured legacy fixture" do
    http = response_http(@legacy.fetch("response"))
    assessment = with_assessment_http(http) { assess_fixture }
    request = http.requests.sole
    assert_equal @legacy.fetch("method"), request.method
    assert_equal @legacy.fetch("endpoint"), "https://#{http.host}#{request.path}"
    assert_equal "Bearer synthetic-key", request["Authorization"]
    assert_equal "application/json", request["Content-Type"]
    assert_equal "application/json", request["Accept"]
    assert_equal @legacy.fetch("serialized_request"), request.body
    assert_equal JSON.parse(request.body), assessment.input.sole.fetch("request")
    assert_equal @legacy.fetch("response"), assessment.result.fetch("calls").sole.fetch("response")
    assert_equal @legacy.fetch("outcome"), assessment.result.slice(*@legacy.fetch("outcome").keys)
    assert_equal({ "model" => "jev-1.14.0", "maximum_requests" => 64, "maximum_cost_usd" => 0.02,
      "maximum_request_bytes" => 524_288, "maximum_response_bytes" => 8_388_608, "read_timeout_seconds" => 60,
      "request_timeout_seconds" => 90, "input_token_price_usd" => 0.000000042 }, assessment.result.dig("configuration", "provider"))
    assert_equal [ true, 443, 5, 60, 10, 0 ],
      [ http.use_ssl, http.port, http.open_timeout, http.read_timeout, http.write_timeout, http.max_retries ]
  end

  test "invalid parsed provider answers are retained but cannot become support" do
    reply = @legacy.fetch("response")
    malformed_responses = [
      reply.merge("answers" => reply.fetch("answers").except("quality_19")),
      reply.deep_merge("answers" => { "unexpected" => { "type" => "noul", "noul" => 0.8 } }),
      reply.deep_merge("answers" => { "quality_19" => { "type" => "choice" } }),
      reply.deep_merge("answers" => { "quality_19" => { "type" => "refusal" } }),
      reply.deep_merge("answers" => { "quality_19" => { "noul" => "0.8" } }),
      reply.deep_merge("answers" => { "quality_19" => { "noul" => 1.01 } }),
      reply.deep_merge("answers" => { "quality_19" => { "noul" => -0.01 } }),
      reply.except("usage"),
      reply.merge("usage" => { "input_tokens" => 100 }),
      reply.deep_merge("usage" => { "input_tokens" => -1 }),
      reply.deep_merge("usage" => { "input_tokens" => "120" })
    ]
    malformed_responses.each do |response|
      assessment = assert_rejected(response_http(response), :invalid_response)
      assert_equal response, assessment.result.fetch("calls").sole.fetch("response")
    end

    mismatch = reply.merge("model" => "jev-latest")
    assessment = assert_rejected(response_http(mismatch), :unsupported_model)
    assert_equal mismatch, assessment.result.fetch("calls").sole.fetch("response")
  end

  test "rejected judgments retain validated usage and price only the verified model" do
    reply = @legacy.fetch("response")
    [
      [ reply.merge("model" => "unverified-model"), :unsupported_model, nil ],
      [ reply.deep_merge("answers" => { "quality_19" => { "noul" => 1.5 } }), :invalid_response, 0.00000504 ],
      [ reply.merge("answers" => reply.fetch("answers").except("quality_19")), :invalid_response, 0.00000504 ],
      [ reply.except("usage"), :invalid_response, nil ]
    ].each do |response, reason, cost|
      assessment = assert_rejected(response_http(response), reason)
      execution = Foundation::AI::Execution.find_by!(business_operation_id: assessment.result.fetch("business_operation_id"))
      assert_equal %w[failed invalid_response], execution.values_at(:status, :failure_kind)
      attempt = execution.attempts.sole
      assert_equal %w[failed responded invalid_response], attempt.values_at(:status, :delivery, :failure_kind)
      assert_equal [ 120, 5 ], attempt.values_at(:input_tokens, :output_tokens) if response.key?("usage")
      assert_nil attempt.input_tokens unless response.key?("usage")
      if cost
        assert_in_delta cost, attempt.cost_usd, 0.000000001
        assert_equal "estimated", attempt.cost_source
      else
        assert_nil attempt.cost_usd
        assert_nil attempt.cost_source
      end
      assert_equal 0, assessment.result.fetch("input_tokens")
      assert_equal 0, assessment.result.fetch("calculated_cost_usd")
    end
  end

  test "valid bigint usage survives an estimate outside the cost column on success and rejection" do
    input_tokens = (2**63) - 1
    reply = @legacy.fetch("response").deep_merge("usage" => { "input_tokens" => input_tokens })
    http = response_http(reply)
    completed = with_assessment_http(http) { assess_fixture }
    rejected = assert_rejected(response_http(reply.deep_merge("answers" => { "quality_19" => { "noul" => 1.5 } })), :invalid_response)

    [ [ completed, "succeeded", nil ], [ rejected, "failed", "invalid_response" ] ].each do |assessment, status, failure_kind|
      execution = Foundation::AI::Execution.find_by!(business_operation_id: assessment.result.fetch("business_operation_id"))
      assert_equal [ status, failure_kind ], execution.values_at(:status, :failure_kind)
      assert_equal [ status, "responded", failure_kind, input_tokens, 5, nil, nil ],
        execution.attempts.sole.values_at(:status, :delivery, :failure_kind, :input_tokens, :output_tokens, :cost_usd, :cost_source)
    end

    assert_equal @legacy.dig("outcome", "selected_quality_ids"), completed.result.fetch("selected_quality_ids")
    assert_equal input_tokens, completed.result.fetch("input_tokens")
    assert_instance_of Float, completed.result.fetch("calculated_cost_usd")
    assert_operator completed.result.fetch("calculated_cost_usd"), :>, 10**10
    assert_equal 0, rejected.result.fetch("input_tokens")
  end

  test "duplicate and malformed JSON and excess response bytes fail before interpretation" do
    body = JSON.generate(@legacy.fetch("response"))
    duplicate_answer = body.sub('"noul":0.6', '"noul":0.1,"noul":0.6')
    duplicate_key = body.sub('"quality_19":', '"quality_19":{},"quality_19":')
    [ duplicate_answer, duplicate_key, body.chop, "" ].each do |bytes|
      assessment = assert_rejected(raw_http(bytes), :invalid_response)
      assert_not assessment.result.fetch("calls").sole.key?("response")
    end
    cap = Registry::QualityManagement::AssessInitialFilmQualities::WORKLOAD_SETTINGS.fetch("maximum_response_bytes")
    assert_rejected(raw_http(body, headers: { "Content-Length" => (cap + 1).to_s }), :too_large)
    assert_rejected(raw_http([ body, " " * cap ]), :too_large)
  end

  test "provider status and delivery uncertainty do not trigger transport retries" do
    { 401 => :authentication, 403 => :authentication, 404 => :not_found, 413 => :too_large,
      429 => :rate_limited, 503 => :http_error }.each do |status, reason|
      assessment = assert_rejected(raw_http("private upstream rejection", status:), reason)
      refute_includes assessment.result.inspect, "private upstream rejection"
      execution = Foundation::AI::Execution.find_by!(business_operation_id: assessment.result.fetch("business_operation_id"))
      kind = status == 429 ? "rate_limit" : "provider_error"
      assert_equal [ "failed", kind ], execution.values_at(:status, :failure_kind)
      assert_equal [ "failed", "responded", kind ], execution.attempts.sole.values_at(:status, :delivery, :failure_kind)
    end
    {
      Net::ReadTimeout.new("private timeout") => :timeout,
      SocketError.new("private transport") => :transport
    }.each do |failure, reason|
      http = TmdbHttp::Connection.new(response: nil, failure:)
      assessment = assert_rejected(http, reason)
      operation_id = assessment.result.fetch("business_operation_id")
      attempt = Foundation::AI::Execution.find_by!(business_operation_id: operation_id).attempts.sole
      assert_equal "unknown", attempt.delivery
      assert_nil attempt.input_tokens
      assert_nil attempt.cost_usd
    end
  end

  test "an elapsed deadline stops a response that stays inside the read timeout" do
    http = response_http(@legacy.fetch("response"))
    http.define_singleton_method(:start) do |&block|
      sleep 0.15
      super(&block)
    end
    settings = Registry::QualityManagement::AssessInitialFilmQualities::WORKLOAD_SETTINGS
    policy = Foundation::AI::TypeSafeRequest.new(settings:, request_timeout_seconds: 0.02)
    error = assert_raises(RubyLLM::ConnectionError) do
      with_assessment_http(http) do
        policy.run do |context|
          Registry::QualityManagement::FilmQualityJudge.judge("Synthetic deadline probe", questions: { signal: { type: :probability } }, context:)
        end
      end
    end
    assert error.timeout?
    assert_equal 60, http.read_timeout
  end

  test "configured call and request byte ceilings reject before dispatch" do
    http = TmdbHttp::Connection.new(response: nil)
    error = assert_raises(Registry::Errors::AssignmentFailed) do
      with_assessment_http(http) { assess_fixture(maximum_requests: 0) }
    end
    assert_equal :request_limit, error.reason
    source = @legacy.fetch("source").merge("title" => "x" * 524_289)
    error = assert_raises(Registry::Errors::AssignmentFailed) do
      with_assessment_http(http) { assess_fixture(source:) }
    end
    assert_equal :too_large, error.reason
    assert_empty http.requests
  end

  test "TypeSafe scopes isolate budgets and captured evidence across fibers, threads and nested calls" do
    settings = Registry::QualityManagement::AssessInitialFilmQualities::WORKLOAD_SETTINGS.merge("maximum_requests" => 1)
    outer, inner, rejected = Array.new(3) { Foundation::AI::TypeSafeRequest.new(settings:) }
    judge = ->(state, context) do
      Registry::QualityManagement::FilmQualityJudge.judge(state,
        questions: { signal: { type: :probability, instructions: "Is the signal present?" } }, context:)
    end
    reply = { "model" => "jev-1.14.0", "answers" => { "signal" => { "type" => "noul", "noul" => 0.8 } },
      "usage" => { "input_tokens" => 31, "output_tokens" => 2 } }
    outer_http = response_http(reply)
    inner_http = response_http(reply.merge("usage" => { "input_tokens" => 17, "output_tokens" => 1 }))
    outer_context = nil

    with_assessment_http(outer_http) do
      outer.run do |context|
        outer_context = context
        unscoped = -> { assert_raises(RubyLLM::ConfigurationError) { judge.call("Unscoped evidence", context) } }
        Fiber.new(&unscoped).resume
        Thread.new(&unscoped).value
        assert_empty outer_http.requests
        assert_nil outer.request

        with_assessment_http(inner_http) do
          inner.run { |nested_context| judge.call("Inner evidence", nested_context) }
        end
        with_assessment_http(response_http(reply.deep_merge("answers" => { "signal" => { "noul" => -1 } }))) do
          assert_raises(RubyLLM::Error) do
            rejected.run { |nested_context| judge.call("Rejected evidence", nested_context) }
          end
        end
        judge.call("Outer evidence", context)
      end
      assert_equal "Outer evidence", outer.request.fetch("state")
      assert_equal 31, outer.raw_usage.fetch("input_tokens")
      assert_raises(RubyLLM::ConfigurationError) { judge.call("Evidence after scope exit", outer_context) }
      assert_raises(RubyLLM::ConfigurationError) { outer.run { |context| judge.call("Over budget", context) } }
      assert_equal :request_limit, outer.reason
    end

    assert_equal "Outer evidence", JSON.parse(outer_http.requests.sole.body).fetch("state")
    assert_equal "Inner evidence", inner.request.fetch("state")
    assert_equal "Rejected evidence", rejected.request.fetch("state")
    assert_equal 17, inner.raw_usage.fetch("input_tokens")
    assert_equal :invalid_response, rejected.reason
  end

  private

  def assessment_for(source: @legacy.fetch("source"))
    Registry::QualityManagement::AssessInitialFilmQualities.new(source:, definitions: @legacy.fetch("definitions"),
      categories: @legacy.fetch("categories"))
  end

  def assess_fixture(source: @legacy.fetch("source"), **limits)
    assessment_for(source:).call(workload_settings: Registry::QualityManagement::AssessInitialFilmQualities::WORKLOAD_SETTINGS.merge(limits.stringify_keys))
  end

  def response_http(response)
    raw_http(JSON.generate(response))
  end

  def raw_http(body, status: 200, headers: {})
    headers = { "Content-Type" => "application/json" }.merge(headers)
    response = TmdbHttp::Response.new(code: status, body:, headers:)
    TmdbHttp::Connection.new(response:)
  end

  def assert_rejected(http, reason)
    assessment = assessment_for
    error = assert_raises(Registry::Errors::AssignmentFailed) { with_assessment_http(http) { assessment.call } }
    assert_equal reason, error.reason
    assert_equal 1, http.requests.size
    assert_empty assessment.result.fetch("support")
    assert_empty assessment.result.fetch("selected_quality_ids")
    assert_equal false, assessment.result.fetch("usage_complete")
    assessment
  end
end
