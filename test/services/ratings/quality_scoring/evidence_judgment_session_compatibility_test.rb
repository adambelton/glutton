require "test_helper"
require_relative "../../../support/ratings_evidence_stub"

class Ratings::EvidenceJudgmentSessionCompatibilityTest < ActiveSupport::TestCase
  include RatingsEvidenceStub

  test "both active policies render the exact captured legacy requests and preserve their results" do
    legacy = JSON.parse(file_fixture("ratings_legacy_judgments.json").read)
    responses = legacy.fetch("responses")
    http = Http.new { |payload| responses.fetch(payload.fetch("state").key?("notes") ? 0 : 1).fetch("response") }
    user = Identity::UserGuest.create!
    judgment_session = Ratings::QualityScoring::EvidenceJudgmentSession.new(user:)
    assessment = with_typesafe_http(http) do
      Ratings::QualityScoring::AssessRatingQualities.new(notes: legacy.fetch("notes"), qualities: legacy.fetch("qualities"),
        rating_value: legacy.fetch("rating_value"), profile_revision_id: 12, profile: legacy.fetch("profile"), trace_id: nil).call(judgment_session:)
    end

    assert_equal legacy.fetch("serialized_requests"), http.requests.map(&:body)
    assert_equal http.requests.map { |request| JSON.parse(request.body) }, assessment.input.pluck("request")
    assert_equal responses, assessment.result.fetch("provider_responses")
    assert_equal legacy.fetch("decisions"), assessment.result.fetch("decisions")
    assert_equal legacy.fetch("determinations"), assessment.result.dig("implicit_assessment", "determinations")
    assert_equal({ "model" => "jev-1.14.0", "maximum_requests" => 4, "maximum_cost_usd" => 0.02,
      "maximum_request_bytes" => 196_608, "maximum_response_bytes" => 2_097_152, "read_timeout_seconds" => 60,
      "request_timeout_seconds" => 90, "input_token_price_usd" => 0.000000042 }, assessment.result.dig("implicit_assessment", "configuration"))
    assert_equal [ true, 443, 5, 60, 10, 0 ],
      [ http.use_ssl, http.port, http.open_timeout, http.read_timeout, http.write_timeout, http.max_retries ]
  end

  test "scoped native choice parsing preserves confidence and rejects incomplete or foreign options" do
    settings = Ratings::QualityScoring::EvidenceJudgmentSession::WORKLOAD_SETTINGS
    policy = Foundation::AI::TypeSafeRequest.new(settings:)
    options = { "left" => "Turns left.", "right" => "Turns right." }
    questions = { direction: { type: :choice, instructions: "Which way?", options: } }
    answer = { "type" => "choice", "choice" => "left", "probabilities" => { "left" => 0.8, "right" => 0.2 }, "confidence" => 0.7 }
    judge = lambda do |reply|
      http = Http.new do
        { "model" => "jev-1.14.0", "answers" => { "direction" => reply }, "usage" => { "input_tokens" => 10, "output_tokens" => 2 } }
      end
      with_typesafe_http(http) do
        policy.run { |context| Ratings::QualityScoring::ProfileEvidenceJudge.judge("Synthetic choice probe", questions:, context:) }
      end
    end

    choice = judge.call(answer).fetch(:direction)
    assert_equal [ "left", 0.7, answer.fetch("probabilities") ], [ choice.choice, choice.confidence, choice.probabilities ]
    [
      answer.except("confidence"),
      answer.merge("choice" => "elsewhere"),
      answer.merge("probabilities" => { "left" => 1.0 })
    ].each do |invalid|
      assert_raises(RubyLLM::Error) { judge.call(invalid) }
    end
  end
end
