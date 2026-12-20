require "test_helper"

# Opt-in with bin/rails test test/live/rating_quality_scores_live.rb.
class RatingQualityScoresLiveTest < ActiveSupport::TestCase
  test "one authorized synthetic case produces the expected quality score" do
    case_id = ENV["RATING_QUALITY_LIVE_CASE"]
    skip "Set RATING_QUALITY_LIVE_CASE to select an approved synthetic case" unless case_id.present?

    token = ENV["RATING_QUALITY_LIVE_TYPESAFE_API_KEY"]
    assert token.present?, "An explicitly approved TypeSafe key is required"

    dataset = YAML.safe_load_file(File.join(__dir__, "rating_quality_score_cases.yml"))
    example = dataset.fetch("cases").select { |entry| entry.fetch("id") == case_id }.sole
    context = RubyLLM.context do |config|
      config.typesafe_api_key = token
      config.max_retries = 0
    end
    judgment_session = Ratings::QualityScoring::EvidenceJudgmentSession.new(context:)
    result = evaluate(example, dataset.fetch("qualities"), judgment_session:)

    report = Rails.root.join("tmp", "rating-quality-live-#{Process.pid}.json")
    File.write(report, JSON.pretty_generate(result), perm: 0o600)
    puts "\nReport: #{report}"
    assert result[:pass], "Review the saved synthetic score, questions and answers"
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
