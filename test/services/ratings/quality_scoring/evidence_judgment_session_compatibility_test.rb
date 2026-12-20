require "test_helper"
require_relative "../../../support/ratings_evidence_stub"

class Ratings::EvidenceJudgmentSessionCompatibilityTest < ActiveSupport::TestCase
  include RatingsEvidenceStub

  test "both specialists preserve question semantics and scores" do
    legacy = JSON.parse(file_fixture("ratings_legacy_judgments.json").read)
    responses = legacy.fetch("responses")
    http = Http.new { |payload| responses.fetch(payload.fetch("state").key?("notes") ? 0 : 1).fetch("response") }
    judgment_session = Ratings::QualityScoring::EvidenceJudgmentSession.new
    assessment = with_typesafe_http(http) do
      Ratings::QualityScoring::AssessRatingQualities.new(notes: legacy.fetch("notes"), qualities: legacy.fetch("qualities"),
        rating_value: legacy.fetch("rating_value"), profile_revision_id: 12, profile: legacy.fetch("profile"), trace_id: nil).call(judgment_session:)
    end

    assert_equal legacy.fetch("serialized_requests").map { |request| JSON.parse(request) }, http.requests.map { |request| JSON.parse(request.body) }
    assert_equal http.requests.map { |request| JSON.parse(request.body) }, assessment.input.pluck("request")
    assert_equal responses, assessment.result.fetch("provider_responses")
    assert_equal legacy.fetch("decisions"), assessment.result.fetch("decisions")
    assert_equal legacy.fetch("determinations"), assessment.result.dig("implicit_assessment", "determinations")
    assert_equal 0, http.max_retries
    assert_operator assessment.result.fetch("estimated_cost_usd"), :>, 0
    assert_operator assessment.result.dig("implicit_assessment", "estimated_cost_usd"), :>, 0
  end
end
