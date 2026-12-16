require "test_helper"
require "dotenv"

# Opt-in with bin/rails test test/live/rating_quality_scores_live.rb.
class RatingQualityScoresLiveTest < ActiveSupport::TestCase
  test "journal and profile questions produce the expected quality scores" do
    budget = ENV["RATING_QUALITY_LIVE_BUDGET_USD"]
    skip "Set RATING_QUALITY_LIVE_BUDGET_USD to opt into live TypeSafe requests" unless budget.present?

    budget = BigDecimal(budget, exception: false)
    assert budget && budget.positive? && budget <= BigDecimal("0.02"), "Set an approved budget of up to US$0.02"
    settings = Dotenv.parse(Rails.root.join(".env.development").to_s).merge(ENV.to_h)
    token = settings["TYPESAFE_API_KEY"]
    assert token.present?, "A TypeSafe API key is required"

    dataset = YAML.safe_load_file(File.join(__dir__, "rating_quality_score_cases.yml"))
    cases = dataset.fetch("cases")
    assert_equal cases.size, cases.pluck("id").uniq.size, "Case IDs must be unique"
    maximum_requests = cases.size + cases.count { |example| example.key?("profile") }
    client = TypeSafeClient.new(token:, profile: :ratings, maximum_requests:, maximum_cost_usd: budget.to_f, trace_payload: false)
    results = cases.map { |example| evaluate(example, dataset.fetch("qualities"), client) }

    report = Rails.root.join("tmp", "rating-quality-live-#{Process.pid}.json")
    File.write(report, JSON.pretty_generate({ model: client.model, maximum_requests:, results: }), perm: 0o600)
    puts "\nReport: #{report}"
    assert_empty results.reject { |result| result[:pass] }.pluck(:id), "Review the saved scores, questions and answers for the failed cases"
  end

  private

  def evaluate(example, definitions, client)
    id, rating, quality, notes, profile = example.values_at("id", "rating", "quality", "notes", "profile")
    expectation = example.slice("score", "source").symbolize_keys
    assessment = Ratings::QualityScoring::EvaluateRatingQualities.new(notes: { "1" => notes },
      qualities: { "1" => definitions.fetch(quality) }, rating_value: rating, profile_revision_id: (1 if profile.present?),
      profile:, trace_id: nil).call(client:)
    direct = assessment.result.fetch("decisions").sole.fetch("determination")
    inferred = assessment.result.dig("implicit_assessment", "determinations", "1")
    _, score = Ratings::RatingQualityScores.for(rating_value: rating, direct:, inferred:)
    actual = { score:, source: evidence_source(direct, inferred) }
    pass = actual == expectation
    puts "#{pass ? 'PASS' : 'MISS'} #{id} expected #{expectation.inspect}, got #{actual.inspect}"
    { id:, pass:, expectation:, actual:, direct:, inferred:, input: assessment.input, output: assessment.result }
  rescue Ratings::Errors::QualityAssessmentFailed => error
    puts "ERROR #{id} #{error.reason}"
    { id:, pass: false, expectation:, error: error.reason }
  end

  def evidence_source(direct, inferred)
    return "journal" if direct.present?
    return "profile" if inferred.present?

    "rating"
  end
end
