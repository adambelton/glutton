require "test_helper"
require_relative "../support/rating_profile_fixture"

# Opt-in with bin/rails test test/live/rating_quality_scores_live.rb.
class RatingQualityScoresLiveTest < ActiveSupport::TestCase
  include RatingProfileFixture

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
    result = evaluate(example, dataset.fetch("qualities"), context:)

    report = Rails.root.join("tmp", "rating-quality-live-#{Process.pid}.json")
    File.write(report, JSON.pretty_generate(result), perm: 0o600)
    puts "\nReport: #{report}"
    assert result[:pass], "Review the saved synthetic score, questions and answers"
  end

  private

  def evaluate(example, definitions, context:)
    id, rating, quality, notes, profile = example.values_at("id", "rating", "quality", "notes", "profile")
    expectation = example.slice("score", "source").symbolize_keys
    film = Registry::Film.create!(title: "Synthetic rating")
    observed_film_quality(film:, quality: quality_categories(:tone).qualities.create!(**definitions.fetch(quality)))
    submitted = Ratings::RatingFilm.create!(user: Identity::UserGuest.create!, film:).submit_rating!(value: rating, notes:)
    publish_rating_profile(submitted, profile) if profile.present?
    set = Ratings::QualityScoring::ScoreRatingQualities.call(rating_id: submitted.id, context:)
    member = set.rating_qualities.sole
    sources = Ratings::RatingQuality::ScoreSources
    source = { sources::RATING_JOURNAL => "journal", sources::GLUTTON_PROFILE => "profile",
      sources::RATING => "rating" }.fetch(member.score_source)
    actual = { score: member.score, source: }
    pass = actual == expectation
    puts "#{pass ? 'PASS' : 'MISS'} #{id} expected #{expectation.inspect}, got #{actual.inspect}"
    { id:, pass:, expectation:, actual:, decisions: set.rating_quality_assessment.decisions,
      evidence: submitted.rating_quality_judgments.pluck(:input, :probabilities) }
  rescue Ratings::Errors::QualityAssessmentFailed => error
    puts "ERROR #{id} #{error.reason}"
    { id:, pass: false, expectation:, error: error.reason }
  end
end
