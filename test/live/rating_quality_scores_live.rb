require "test_helper"
require "dotenv"

# Opt-in with bin/rails test test/live/rating_quality_scores_live.rb.
class RatingQualityScoresLiveTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  test "one authorized synthetic case produces the expected quality score" do
    case_id = ENV["RATING_QUALITY_LIVE_CASE"]
    skip "Set RATING_QUALITY_LIVE_CASE to select an approved synthetic case" unless case_id.present?

    budget = BigDecimal(ENV.fetch("RATING_QUALITY_LIVE_BUDGET_USD", ""), exception: false)
    assert_equal Ratings::QualityScoring::EvidenceJudgmentSession::WORKLOAD_SETTINGS.fetch("maximum_cost_usd"), budget,
      "Approve the configured US$0.02 workload allowance"
    settings = Dotenv.parse(Rails.root.join(".env.development").to_s).merge(ENV.to_h)
    token = settings["TYPESAFE_API_KEY"]
    assert token.present?, "A TypeSafe API key is required"

    dataset = YAML.safe_load_file(File.join(__dir__, "rating_quality_score_cases.yml"))
    example = dataset.fetch("cases").select { |entry| entry.fetch("id") == case_id }.sole
    previous_token = RubyLLM.config.typesafe_api_key
    RubyLLM.config.typesafe_api_key = token
    user = Identity::UserGuest.create!
    judgment_session = Ratings::QualityScoring::EvidenceJudgmentSession.new(user:)
    result = evaluate(example, dataset.fetch("qualities"), judgment_session:)

    report = Rails.root.join("tmp", "rating-quality-live-#{Process.pid}.json")
    File.write(report, JSON.pretty_generate(result), perm: 0o600)
    puts "\nReport: #{report}"
    assert result[:pass], "Review the saved synthetic score, questions and answers"
  ensure
    user&.destroy_with_activity!
    RubyLLM.config.typesafe_api_key = previous_token if user.present?
  end

  private

  def evaluate(example, definitions, judgment_session:)
    id, rating, quality, notes, profile = example.values_at("id", "rating", "quality", "notes", "profile")
    expectation = example.slice("score", "source").symbolize_keys
    assessment = Ratings::QualityScoring::AssessRatingQualities.new(notes: { "1" => notes },
      qualities: { "1" => definitions.fetch(quality) }, rating_value: rating, profile_revision_id: (1 if profile.present?),
      profile:, trace_id: nil).call(judgment_session:)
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
