require "test_helper"
require_relative "../../../support/ratings_evidence_stub"
require_relative "../../../support/rating_profile_fixture"

class Ratings::EvidenceJudgmentCompatibilityTest < ActiveSupport::TestCase
  include RatingsEvidenceStub
  include RatingProfileFixture

  test "both specialists preserve the original wire requests, interpretation and native accounting" do
    legacy = JSON.parse(file_fixture("ratings_legacy_judgments.json").read)
    film = Registry::Film.create!(title: "Wire contract")
    legacy.fetch("qualities").each do |id, definition|
      observed_film_quality(film:, quality: quality_categories(:tone).qualities.create!(id:, **definition))
    end
    lineage = Ratings::RatingFilm.create!(user: Identity::UserGuest.create!, film:)
    rating = lineage.ratings.create!(id: 41, value: legacy.fetch("rating_value"), notes: legacy.fetch("notes").fetch("41"))
    publish_rating_profile(rating, legacy.fetch("profile"))
    responses = legacy.fetch("responses")
    http = Http.new { |payload| responses.fetch(payload.fetch("state").key?("notes") ? 0 : 1).fetch("response") }
    set = score_with(rating, http)
    assessment = set.rating_quality_assessment

    assert_equal legacy.fetch("serialized_requests").map { |request| JSON.parse(request) }, http.requests.map { |request| JSON.parse(request.body) }
    assert_equal legacy.fetch("decisions").to_h { |d| [ d["quality_id"].to_s, d["determination"] ] }, assessment.decisions.fetch("journal")
    assert_equal legacy.fetch("determinations"), assessment.decisions.fetch("profile")
    journal_id, profile_id = legacy.fetch("qualities").keys
    assert_equal [ "rating_journal", "reinforces" ], assessment.resolved_evidence_for(journal_id)
    assert_equal [ "glutton_profile", "reinforces" ], assessment.resolved_evidence_for(profile_id)
    assert_equal [ 5, 3 ], set.rating_qualities.order(:quality_id).pluck(:score)
    assert_equal 0, http.max_retries
    rating.rating_evidence_judgments.each { |batch| assert_operator batch.provenance.fetch("calculated_cost_usd"), :>, 0 }
  end
end
