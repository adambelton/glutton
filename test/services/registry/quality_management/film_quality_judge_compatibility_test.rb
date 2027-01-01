require "test_helper"
require_relative "../../../support/quality_assessment_sources"

class Registry::FilmQualityJudgeCompatibilityTest < ActiveSupport::TestCase
  include QualityAssessmentSources

  setup do
    @film = imported_assignment_film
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
    judgment = assessment.film_quality_judgment
    assert_equal JSON.parse(request.body), judgment.input.slice("questions", "state").merge("model" => judgment.model)
    expected = @legacy.fetch("outcome")
    assert_equal expected.fetch("support"), judgment.probabilities
    assert_equal expected.fetch("selected_quality_ids"), assessment.selected_quality_ids
    decisions = expected.fetch("selection_decisions").map { |d| d.slice("quality_id", "quality_category_id", "rank", "reason") }
    assert_equal decisions, assessment.output.fetch("selection_decisions")
    assert_equal expected.fetch("input_tokens"), judgment.provenance.fetch("input_tokens")
    assert_equal expected.fetch("calculated_cost_usd"), judgment.provenance.fetch("calculated_cost_usd")
    assert_equal 0, http.max_retries
  end

  test "invalid parsed provider answers leave no artefacts" do
    reply = @legacy.fetch("response")
    malformed_responses = [
      reply.except("model"),
      reply.except("answers"),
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
      reply.deep_merge("usage" => { "input_tokens" => -1 })
    ]
    malformed_responses.each do |response|
      assert_rejected(response_http(response), :invalid_response)
    end

    mismatch = reply.merge("model" => "jev-latest")
    assert_rejected(response_http(mismatch), :invalid_response)
  end

  test "oversized evidence is rejected before dispatch" do
    http = TmdbHttp::Connection.new(response: nil)
    source = @legacy.fetch("source").merge("title" => "x" * 524_289)
    error = assert_raises(Registry::Errors::AssignmentFailed) do
      with_assessment_http(http) { assess_fixture(source:) }
    end
    assert_equal :too_large, error.reason
    assert_empty http.requests
    assert_empty @film.film_quality_judgments
    assert_empty @film.film_quality_assessments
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
          Registry::QualityManagement::AssignInitialFilmQualities::FilmQualityJudge.judge("Nested evidence", context: nested,
            questions: JSON.parse(request.body).fetch("questions").transform_values { |question| question.merge("type" => :probability) })
        end
      end.resume
      outer_request.call(request, &reply)
    end

    workers = [ [ left_http, left ], [ right_http, right ] ].map do |http, context|
      Thread.new do
        with_assessment_http(http) do
          Registry::QualityManagement::AssignInitialFilmQualities::FilmQualityJudge.judge("Concurrent evidence", context:,
            questions: JSON.parse(@legacy.fetch("serialized_request")).fetch("questions").transform_values { |q| q.merge("type" => :probability) })
        end
      end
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
    assert_empty @film.film_quality_judgments
    assert_empty @film.film_quality_assessments
  end

  private

  def assess_fixture(source: @legacy.fetch("source"), context: nil)
    capability = Registry::QualityManagement::AssignInitialFilmQualities
    source = @film.quality_source.merge(source)
    definitions = @legacy.fetch("definitions")
    judgment = capability::ObtainFilmQualityJudgment.new(film: @film, source:, definitions:).call(context:)
    capability::AssessInitialFilmQualities.new(judgment:, source:, definitions:, categories: @legacy.fetch("categories")).call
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
    error = assert_raises(Registry::Errors::AssignmentFailed) { with_assessment_http(http) { assess_fixture } }
    assert_equal reason, error.reason
    assert_nil error.cause
    assert_equal 1, http.requests.size
    assert_empty @film.film_quality_judgments
    assert_empty @film.film_quality_assessments
    assert_empty @film.film_quality_sets
  end
end
