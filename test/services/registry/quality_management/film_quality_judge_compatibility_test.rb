require "test_helper"
require_relative "../../../support/quality_assessment_sources"

class Registry::FilmQualityJudgeCompatibilityTest < ActiveSupport::TestCase
  include QualityAssessmentSources

  setup do
    @legacy = JSON.parse(file_fixture("registry_legacy_judgment.json").read)
  end

  test "native judgment preserves typed questions and attribution" do
    http = response_http(@legacy.fetch("response"))
    assessment = with_assessment_http(http) { assess_fixture }
    request = http.requests.sole
    assert_equal @legacy.fetch("method"), request.method
    assert_equal @legacy.fetch("endpoint"), "https://#{http.host}#{request.path}"
    assert_equal "Bearer synthetic-key", request["Authorization"]
    assert_equal "application/json", request["Content-Type"]
    assert_equal JSON.parse(@legacy.fetch("serialized_request")), JSON.parse(request.body)
    assert_equal JSON.parse(request.body), assessment.input.sole.fetch("request")
    assert_equal @legacy.fetch("response"), assessment.result.fetch("calls").sole.fetch("response")
    assert_equal @legacy.fetch("outcome"), assessment.result.slice(*@legacy.fetch("outcome").keys)
    assert_equal 0, http.max_retries
  end

  test "invalid parsed provider answers are retained but cannot become support" do
    reply = @legacy.fetch("response")
    malformed_responses = [
      reply.merge("answers" => reply.fetch("answers").except("quality_19")),
      reply.merge("answers" => "SYNTHETIC_MALFORMED_JEV_ANSWER"),
      reply.deep_merge("answers" => { "unexpected" => { "type" => "noul", "noul" => 0.8 } }),
      reply.deep_merge("answers" => { "quality_19" => { "type" => "choice" } }),
      reply.deep_merge("answers" => { "quality_19" => { "type" => "refusal" } }),
      reply.deep_merge("answers" => { "quality_19" => { "noul" => "0.8" } }),
      reply.deep_merge("answers" => { "quality_19" => { "noul" => 1.01 } }),
      reply.deep_merge("answers" => { "quality_19" => { "noul" => -0.01 } }),
      reply.except("usage"),
      reply.merge("usage" => { "input_tokens" => 100 }),
      reply.deep_merge("usage" => { "input_tokens" => -1 }),
      reply.deep_merge("usage" => { "input_tokens" => "120" }),
      reply.deep_merge("usage" => { "input_tokens" => [ "SYNTHETIC_PRIVATE_JEV_USAGE" ] })
    ]
    malformed_responses.each do |response|
      assessment = assert_rejected(response_http(response), :invalid_response)
      assert_equal "failed", assessment.result.fetch("calls").sole.fetch("status")
    end

    mismatch = reply.merge("model" => "jev-latest")
    assessment = assert_rejected(response_http(mismatch), :invalid_response)
    assert_equal mismatch, assessment.result.fetch("calls").sole.fetch("response")
  end

  test "oversized evidence is rejected before dispatch" do
    http = TmdbHttp::Connection.new(response: nil)
    source = @legacy.fetch("source").merge("title" => "x" * 524_289)
    error = assert_raises(Registry::Errors::AssignmentFailed) do
      with_assessment_http(http) { assess_fixture(source:) }
    end
    assert_equal :too_large, error.reason
    assert_empty http.requests
  end

  test "concurrent and nested judge contexts keep credentials at their own transport boundaries" do
    left_http, right_http, nested_http = Array.new(3) { response_http(@legacy.fetch("response")) }
    left, right, nested = %w[left right nested].map do |label|
      RubyLLM.context { |config| config.typesafe_api_key = "isolated-#{label}" }
    end
    outer_request = left_http.method(:request)
    left_http.define_singleton_method(:request) do |request, &reply|
      Fiber.new do
        TypeSafeTransportStub.with_http(nested_http) do
          Registry::QualityManagement::FilmQualityJudge.judge("Nested evidence", context: nested,
            questions: JSON.parse(request.body).fetch("questions").transform_values { |question| question.merge("type" => :probability) })
        end
      end.resume
      outer_request.call(request, &reply)
    end

    workers = [ [ left_http, left ], [ right_http, right ] ].map do |http, context|
      Thread.new { with_assessment_http(http) { assess_fixture(context:) } }
    end
    workers.each(&:value)
    assert_equal [ "Bearer isolated-left", "Bearer isolated-right", "Bearer isolated-nested" ],
      [ left_http, right_http, nested_http ].map { |http| http.requests.sole["Authorization"] }
  end

  test "an explicit missing judge key never dispatches with the global key" do
    context = RubyLLM.context { |config| config.typesafe_api_key = nil }
    http = TmdbHttp::Connection.new(response: nil)
    error = assert_raises(Registry::Errors::AssignmentFailed) do
      with_assessment_http(http) { assess_fixture(context:) }
    end
    assert_equal :configuration, error.reason
    assert_empty http.requests
  end

  private

  def assessment_for(source: @legacy.fetch("source"))
    Registry::QualityManagement::AssessInitialFilmQualities.new(source:, definitions: @legacy.fetch("definitions"),
      categories: @legacy.fetch("categories"))
  end

  def assess_fixture(source: @legacy.fetch("source"), context: nil)
    assessment_for(source:).call(context:)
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
    assert_nil error.cause
    refute_includes error.full_message, "SYNTHETIC_PRIVATE_JEV_USAGE"
    assert_equal 1, http.requests.size
    assert_empty assessment.result.fetch("support")
    assert_empty assessment.result.fetch("selected_quality_ids")
    assert_equal false, assessment.result.fetch("usage_complete")
    assessment
  end
end
