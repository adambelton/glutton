require "test_helper"
require_relative "../../../support/ratings_evidence_stub"

require Rails.root.join("test/support/taste_profile_transport_stub")

class Ratings::ScoreRatingQualitiesTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include TasteProfileTransportStub
  include RatingsEvidenceStub

  Score = Ratings::QualityScoring::ScoreRatingQualities

  setup do
    @film = Registry::Film.create!(title: "Assessed film")
    @user = Identity::UserGuest.create!
    @rating_film = Ratings::RatingFilm.create!(user: @user, film: @film)
    category = quality_categories(:tone)
    @quality, @other_quality = [ "Dread", "Isolation" ].map do |name|
      quality = category.qualities.create!(name:)
      observed_film_quality(film: @film, quality:)
      quality
    end
  end

  test "bundles expression and quality pairs and applies only judgments that meet the threshold" do
    rating = submit([ "Dread builds slowly.", "I liked the sound." ])
    requests = []
    http = ratings_http do |**request|
      requests << request
      response(request.fetch(:questions), {
        "notes_#{rating.id}_quality_#{@quality.id}_reinforces" => 0.80,
        "notes_#{rating.id}_quality_#{@other_quality.id}_reinforces" => 0.79
      })
    end

    set = score_with(rating, http)

    assert_equal 10, set.rating_quality_assessment.journal_judgment.probabilities.size
    assert_equal 10, requests.sole.fetch(:questions).size
    assert_equal [ :notes, :qualities ], requests.sole.fetch(:state).keys.sort
    assert_includes requests.sole.fetch(:questions).fetch("notes_#{rating.id}_quality_#{@quality.id}_reinforces").fetch("instructions"),
      "contribute to why the viewer liked the film"
    assert_equal rating, set.rating_quality_assessment.journal_judgment.rating
    assert_equal({ @quality.id => 5, @other_quality.id => 2 }, set.rating_qualities.pluck(:quality_id, :score).to_h)
    assert_equal rating.reload.current_rating_quality_set, score_with(rating, no_call_http)
  end

  test "a film with 28 qualities and three expressions fits the Ratings request guard" do
    category = quality_categories(:tone)
    26.times do |index|
      quality = category.qualities.create!(name: "Additional quality #{index}",
        match_rule: "A sustained sense of unease that changes how the viewer interprets the setting.",
        not_sufficient: "An isolated surprise without an effect on the viewer’s sense of the setting.")
      observed_film_quality(film: @film, quality:)
    end
    rating = submit([ "Dread builds slowly.", "The sound stood out.", "I liked the atmosphere." ])
    http = Http.new { |payload| response(payload.fetch("questions")) }

    set = score_with(rating, http)

    assert_equal 140, JSON.parse(http.requests.sole.body).fetch("questions").size
    assert_equal 28, set.rating_qualities.count
  end

  test "maximum-length multiline notes fit in one request" do
    category = quality_categories(:tone)
    26.times do |index|
      quality = category.qualities.create!(name: "Additional quality #{index}",
        match_rule: "A sustained sense of unease that changes how the viewer interprets the setting.",
        not_sufficient: "An isolated surprise without an effect on the viewer’s sense of the setting.")
      observed_film_quality(film: @film, quality:)
    end
    rating = submit([ "👻" * Ratings::Rating::MAX_NOTES_LENGTH ])
    http = Http.new do |payload|
      response(payload.fetch("questions")).merge("usage" => { "input_tokens" => JSON.generate(payload).bytesize / 2, "output_tokens" => 2 })
    end

    set = score_with(rating, http)

    assert_equal 1, http.requests.size
    sent = http.requests.map { |request| JSON.parse(request.body) }
    assert_equal 140, sent.sum { |payload| payload.fetch("questions").size }
    assert_equal sent.sole.fetch("questions"), set.rating_quality_assessment.journal_judgment.input.fetch("questions")
    assert_equal 28, set.rating_qualities.count
  end

  test "assesses only qualities without journal evidence against the captured profile" do
    rating = submit([ "Dread builds slowly." ])
    add_profile_evidence(@user)
    revision = publish_profile
    phases = []
    http = Http.new do |payload|
      questions = payload.fetch("questions")
      state = payload.fetch("state")
      phases << state.keys
      if state.key?("notes")
        response(questions, { "notes_#{rating.id}_quality_#{@quality.id}_reinforces" => 0.80 })
      else
        assert_equal %w[qualities taste_profile], state.keys.sort
        assert_equal revision.profile, state.fetch("taste_profile")
        assert_equal [ @other_quality.id.to_s ], state.fetch("qualities").keys
        assert_includes questions.fetch("quality_#{@other_quality.id}_reinforces").fetch("instructions"),
          "contributed to why the viewer liked the film"
        response(questions, questions.keys.grep(/_reinforces\z/).index_with(0.80))
      end
    end

    set = score_with(rating, http)

    assert_equal 2, phases.size
    assert_equal revision.id, set.rating_quality_assessment.taste_profile_revision_id
    assert_equal({ @quality.id => [ "rating_journal", 5 ], @other_quality.id => [ "glutton_profile", 3 ] },
      set.rating_qualities.pluck(:quality_id, :score_source, :score).to_h { |id, source, score| [ id, [ source, score ] ] })
    assert_equal rating.reload.current_rating_quality_set, score_with(rating, no_call_http)
  end

  test "a Profile policy change reuses journal evidence and invalidates only Profile groups" do
    rating = submit([ "Dread builds slowly." ])
    add_profile_evidence(@user)
    publish_profile
    original = score_with(rating, ratings_http { |questions:, **| response(questions) })
    policy = Score::ProfileEvidenceJudge
    active = policy.method(:question_policy)
    candidate = active.call.merge("version" => "2")
    candidate.fetch("questions")["additional_context"] = { "type" => "noul", "instructions" => "Is the context clear?" }
    stub_const(policy, :VERSION, "2") do
      policy.define_singleton_method(:question_policy) { candidate }
      http = ratings_http do |questions:, state:, **|
        assert state.key?(:taste_profile)
        response(questions, questions.keys.grep(/_reinforces$/).index_with(0.80))
      end
      replacement = score_with(rating, http)
      assert_equal 1, http.requests.size
      assert_equal original.rating_quality_assessment.journal_judgment_id, replacement.rating_quality_assessment.journal_judgment_id
      assert_equal [ 2, 2 ], original.rating_qualities.pluck(:score)
      assert_equal [ 3, 3 ], replacement.rating_qualities.pluck(:score)
      batch = replacement.rating_quality_assessment.profile_judgments.sole
      requested = JSON.parse(http.requests.sole.body).fetch("questions")
      assert_equal requested, batch.input.fetch("questions")
      assert_equal requested.keys.sort, batch.probabilities.keys.sort
      assert_equal requested.keys.index_with(batch.id), replacement.rating_quality_assessment.profile_origins
      assert_includes batch.answers_for(@quality.id), "additional_context"
      missing = "quality_#{@quality.id}_additional_context"
      assert_raises(ActiveRecord::RecordInvalid) do
        rating.rating_quality_judgments.create!(kind: "profile", rating_film: @rating_film,
          taste_profile_revision: batch.taste_profile_revision, model: batch.model, inference_policy_version: "2",
          input: batch.input.merge("questions" => requested.except(missing)), provenance: batch.provenance,
          probabilities: batch.probabilities.except(missing))
      end
      assert_equal replacement, score_with(rating, no_call_http)
    end
  ensure
    policy.define_singleton_method(:question_policy, active) if active
  end

  test "a scoring change reuses interpretation and composition changes reuse both judgments" do
    rating = submit([ "Dread builds slowly." ])
    add_profile_evidence(@user)
    publish_profile
    first = score_with(rating, ratings_http { |questions:, **| response(questions) })
    assert_equal 2, rating.rating_quality_judgments.count
    stub_const(Ratings::RatingQualityScores, :VERSION, "2") do
      rescored = score_with(rating, no_call_http)
      assert_equal first.rating_quality_assessment, rescored.rating_quality_assessment
      refute_equal first, rescored
      assert_equal "2", rescored.scoring_policy_version
      stub_const(Score::AssessRatingQualities, :VERSION, "2") do
        recomposed = score_with(rating, no_call_http)
        refute_equal first.rating_quality_assessment, recomposed.rating_quality_assessment
        assert_equal first.rating_quality_assessment.profile_origins, recomposed.rating_quality_assessment.profile_origins
        assert_equal recomposed, score_with(rating, no_call_http)
        assert_equal recomposed, rating.reload.current_rating_quality_set
      end
    end
    assert_equal 2, rating.rating_quality_judgments.count
    assert_equal 2, rating.rating_quality_assessments.count
    assert_equal 3, rating.rating_quality_sets.count
    assert_equal 6, rating.rating_quality_sets.sum { |set| set.rating_qualities.count }
    assert_equal rating.current_rating_quality_set.rating_qualities.ids.sort, rating.rating_qualities.ids.sort
    assert_equal 2, rating.rating_qualities.count
  end

  test "baseline scoring and replay need neither Judge configuration" do
    rating = submit([])
    stub_const(Score::JournalEvidenceJudge, :VERSION, "unavailable") do
      stub_const(Score::ProfileEvidenceJudge, :VERSION, "unavailable") do
        set = score_with(rating, no_call_http)
        assert_equal [ Ratings::RatingQuality::ScoreSources::RATING ], set.rating_qualities.pluck(:score_source).uniq
        assert_equal set, score_with(rating, no_call_http)
      end
    end
  end

  test "a required Profile policy must resolve even on replay, without a journal policy" do
    rating = submit([])
    2.times { add_profile_evidence(@user) }
    publish_profile
    stub_const(Score::JournalEvidenceJudge, :VERSION, "unavailable") do
      stub_const(Score::ProfileEvidenceJudge, :VERSION, "unavailable") do
        assert_raises(Errno::ENOENT) { score_with(rating, no_call_http) }
        assert_nil rating.reload.current_rating_quality_set
      end
      first = score_with(rating, ratings_http { |questions:, **| response(questions) })
      assert_equal first, score_with(rating, no_call_http)
      stub_const(Score::ProfileEvidenceJudge, :VERSION, "unavailable") do
        assert_raises(Errno::ENOENT) { score_with(rating, no_call_http) }
        assert_equal first, rating.reload.current_rating_quality_set
      end
    end
  end

  test "fully resolved journal ignores a later profile publication" do
    rating = submit([ "Dread and isolation were great." ])
    http = ratings_http { |questions:, **| response(questions, questions.keys.grep(/_reinforces$/).index_with(0.9)) }
    first = stub_const(Score::ProfileEvidenceJudge, :VERSION, "unavailable") do
      score_with(rating, http)
    end
    add_profile_evidence(@user)
    publish_profile
    stub_const(Score::ProfileEvidenceJudge, :VERSION, "unavailable") do
      assert_equal first, score_with(rating, no_call_http)
    end
    assert_nil first.rating_quality_assessment.taste_profile_revision_id
    assert_equal 1, rating.rating_quality_judgments.count
    assert_equal 1, rating.rating_quality_assessments.count
    assert_equal 1, rating.rating_quality_sets.count
  end

  test "same-lineage revisions extend Profile groups while a changed reaction invalidates them" do
    rating = submit([ "Dread worked." ])
    add_profile_evidence(@user)
    publish_profile
    http = ratings_http do |questions:, **|
      response(questions, { "notes_#{rating.id}_quality_#{@quality.id}_reinforces" => 0.91 })
    end
    original = score_with(rating, http).rating_quality_assessment
    revised = @rating_film.revise_rating!(previous_rating_id: rating.id, value: "pretty_good", notes: "Uncertain.")
    replacement = score_with(revised, http).rating_quality_assessment
    assert_equal [ @quality.id.to_s ], JSON.parse(http.requests.last.body).dig("state", "qualities").keys
    assert_equal 4, http.requests.count
    assert_equal 6, replacement.profile_origins.size
    assert_equal original.profile_origins, replacement.profile_origins.slice(*original.profile_origins.keys)
    assert_equal [ rating.id, revised.id ].sort, replacement.profile_judgments.pluck(:rating_id).sort
    changed = @rating_film.revise_rating!(previous_rating_id: revised.id, value: "garbage")
    result = score_with(changed, http)
    assert_equal 5, http.requests.count
    assert_equal 2, JSON.parse(http.requests.last.body).dig("state", "qualities").size
    assert_equal changed, result.rating_quality_assessment.profile_judgments.sole.rating
  end

  test "a newer cleared revision replaces an older applied profile and preserves score history" do
    previous = submit([ "Dread builds slowly." ])
    add_profile_evidence(@user)
    revision = publish_profile
    rating = @rating_film.revise_rating!(previous_rating_id: previous.id, value: Ratings::Rating::Values::NOT_FOR_ME)
    http = ratings_http do |state:, questions:|
      assert state.key?(:taste_profile)
      assert_equal revision.profile, state.fetch(:taste_profile)
      response(questions, { "quality_#{@quality.id}_reinforces" => 0.80, "quality_#{@other_quality.id}_reinforces" => 0.79 })
    end

    set = score_with(rating, http)

    assert_equal revision.id, set.rating_quality_assessment.taste_profile_revision_id
    assert_equal({ @quality.id => -3, @other_quality.id => -1 }, set.rating_qualities.pluck(:quality_id, :score).to_h)

    cleared = publish_profile
    assert_empty cleared.profile
    cleared_set = score_with(rating, no_call_http)
    assert_empty cleared_set.rating_quality_assessment.profile_origins
    assert_equal [ -1, -1 ], cleared_set.rating_qualities.pluck(:score)
    assert_equal [ -3, -1 ], set.rating_qualities.order(:quality_id).pluck(:score)
    assert_equal rating.reload.current_rating_quality_set, score_with(rating, no_call_http)

    assert_nil Score::AcceptRatingQualityScores.call(rating:, assessment: set.rating_quality_assessment,
      expected_head: cleared_set.id, scoring_version: Ratings::RatingQualityScores::VERSION)
    assert_equal cleared_set, rating.reload.current_rating_quality_set
  end

  test "an older assessment finishing last cannot publish over a newer profile revision" do
    previous = submit([ "Dread builds slowly." ])
    add_profile_evidence(@user)
    publish_profile
    rating = @rating_film.revise_rating!(previous_rating_id: previous.id, value: Ratings::Rating::Values::BRILLIANT)
    newer_set = nil
    http = ratings_http do |questions:, **|
      cleared = publish_profile
      newer_set = score_with(rating, no_call_http)
      assert_equal cleared.id, newer_set.rating_quality_assessment.taste_profile_revision_id
      response(questions, questions.keys.grep(/_reinforces\z/).index_with(0.99))
    end

    result = score_with(rating, http)

    assert_nil result
    assert_equal newer_set, rating.rating_quality_sets.sole
    assert_equal 2, rating.rating_quality_assessments.count
    assert_equal [ 2, 2 ], newer_set.rating_qualities.pluck(:score)
  end

  test "a journal exception outweighs execution criticism and conflicting journal judgments fall back to profile" do
    rating = @rating_film.submit_rating!(value: "garbage",
      notes: "I love practical effects, but the movement looked rubbery.")
    add_profile_evidence(@user)
    publish_profile
    http = ratings_http do |state:, questions:, **|
      if state.key?(:notes)
        assert_includes questions.fetch("notes_#{rating.id}_quality_#{@quality.id}_exception").fetch("instructions"),
          "which they disliked"
        response(questions, {
          "notes_#{rating.id}_quality_#{@quality.id}_exception" => 0.95,
          "notes_#{rating.id}_quality_#{@quality.id}_criticises_execution" => 0.95,
          "notes_#{rating.id}_quality_#{@other_quality.id}_reinforces" => 0.90,
          "notes_#{rating.id}_quality_#{@other_quality.id}_exception" => 0.85
        })
      else
        assert_equal [ @other_quality.id.to_s ], state.fetch(:qualities).keys
        assert_includes questions.fetch("quality_#{@other_quality.id}_exception").fetch("instructions"), "which they disliked"
        response(questions, { "quality_#{@other_quality.id}_exception" => 0.91 })
      end
    end

    set = score_with(rating, http)

    assert_equal({ @quality.id => 5, @other_quality.id => 0 }, set.rating_qualities.pluck(:quality_id, :score).to_h)
    assert_equal({ "rating_journal" => 1, "glutton_profile" => 1, "rating" => 0 },
      Ratings::QualityScoring::CountPreferenceEvidence.call(user_id: @user.id))
  end

  test "journal execution praise earns three points and journal exclusion overrides Profile evidence" do
    rating = @rating_film.submit_rating!(value: "pretty_good",
      notes: "The effects looked great. Isolation did not affect my rating.")
    add_profile_evidence(@user)
    publish_profile
    http = ratings_http do |state:, questions:, **|
      assert state.key?(:notes)
      response(questions, {
        "notes_#{rating.id}_quality_#{@quality.id}_praises_execution" => 0.95,
        "notes_#{rating.id}_quality_#{@other_quality.id}_ruled_out" => 0.95
      })
    end

    set = score_with(rating, http)

    assert_equal({ @quality.id => [ "rating_journal", 3 ], @other_quality.id => [ "rating_journal", 0 ] },
      set.rating_qualities.pluck(:quality_id, :score_source, :score).to_h { |id, source, score| [ id, [ source, score ] ] })
    assert_equal({ "rating_journal" => 2, "glutton_profile" => 0, "rating" => 0 },
      Ratings::QualityScoring::CountPreferenceEvidence.call(user_id: @user.id))
  end

  test "disliking a quality in a positive film records negative points and execution criticism records zero" do
    rating = @rating_film.submit_rating!(value: "pretty_good",
      notes: "I liked the film overall despite the dread. The sense of isolation felt forced.")
    http = ratings_http do |questions:, **|
      response(questions, {
        "notes_#{rating.id}_quality_#{@quality.id}_exception" => 0.95,
        "notes_#{rating.id}_quality_#{@other_quality.id}_criticises_execution" => 0.95
      })
    end

    set = score_with(rating, http)

    assert_equal({ @quality.id => -5, @other_quality.id => 0 }, set.rating_qualities.pluck(:quality_id, :score).to_h)
  end

  test "valuing a quality earns three points in a negatively rated film even when execution is also criticised" do
    rating = @rating_film.submit_rating!(value: "not_for_me",
      notes: "I wanted the dread to build, but the reveal came too early. The sense of isolation felt forced.")
    http = ratings_http do |questions:, **|
      assert_includes questions.fetch("notes_#{rating.id}_quality_#{@quality.id}_praises_execution").fetch("instructions"),
        "valued what"
      response(questions, {
        "notes_#{rating.id}_quality_#{@quality.id}_praises_execution" => 0.80,
        "notes_#{rating.id}_quality_#{@quality.id}_criticises_execution" => 0.89,
        "notes_#{rating.id}_quality_#{@other_quality.id}_praises_execution" => 0.79,
        "notes_#{rating.id}_quality_#{@other_quality.id}_criticises_execution" => 0.89
      })
    end

    set = score_with(rating, http)

    assert_equal({ @quality.id => 3, @other_quality.id => 0 }, set.rating_qualities.pluck(:quality_id, :score).to_h)
    assert_equal({ "rating_journal" => 2, "glutton_profile" => 0, "rating" => 0 },
      Ratings::QualityScoring::CountPreferenceEvidence.call(user_id: @user.id))
  end

  test "a changed journal policy reassesses notes for the same profile and preserves scores if the provider fails" do
    previous = submit([ "I wanted more of the dreadful atmosphere." ])
    add_profile_evidence(@user)
    profile = publish_profile
    rating = @rating_film.revise_rating!(previous_rating_id: previous.id, value: "not_for_me", notes: previous.notes)
    http = ratings_http do |questions:, state:, **|
      probabilities = if state.key?(:notes)
        { "notes_#{rating.id}_quality_#{@quality.id}_praises_execution" => 0.90 }
      else
        {}
      end
      response(questions, probabilities)
    end
    older = stub_const(Ratings::QualityScoring::ScoreRatingQualities::JournalEvidenceJudge, :VERSION, "1") do
      score_with(rating, http)
    end
    assert_equal profile.id, older.rating_quality_assessment.taste_profile_revision_id
    assert_equal [ -1, 3 ], older.rating_qualities.pluck(:score).sort

    failed = ratings_http { raise Net::ReadTimeout }
    assert_raises Ratings::Errors::QualityAssessmentFailed do
      score_with(rating, failed)
    end
    assert_equal older, rating.rating_quality_sets.sole

    replacement = score_with(rating, http)
    assert_equal profile.id, replacement.rating_quality_assessment.taste_profile_revision_id
    assert_equal 3, http.requests.count
    assert_equal older.rating_quality_assessment.profile_origins, replacement.rating_quality_assessment.profile_origins
    assert_equal({ @quality.id => 3, @other_quality.id => -1 }, replacement.rating_qualities.pluck(:quality_id, :score).to_h)
    assert_equal [ -1, 3 ], older.rating_qualities.pluck(:score).sort
    assert_equal rating.reload.current_rating_quality_set, score_with(rating, no_call_http)
  end

  test "a changed journal policy queries the profile only for newly unresolved qualities" do
    retained_quality = quality_categories(:tone).qualities.create!(name: "Bleakness")
    observed_film_quality(film: @film, quality: retained_quality)
    rating = submit([ "The atmosphere and isolation stood out." ])
    add_profile_evidence(@user)
    publish_profile
    old_http = ratings_http do |questions:, state:, **|
      supported = if state.key?(:notes)
        "notes_#{rating.id}_quality_#{@quality.id}_reinforces"
      else
        "quality_#{retained_quality.id}_reinforces"
      end
      response(questions, { supported => 0.90 })
    end
    older = stub_const(Ratings::QualityScoring::ScoreRatingQualities::JournalEvidenceJudge, :VERSION, "1") do
      score_with(rating, old_http)
    end
    http = ratings_http do |questions:, state:|
      if state.key?(:notes)
        response(questions, { "notes_#{rating.id}_quality_#{@other_quality.id}_reinforces" => 0.90 })
      else
        assert_equal [ @quality.id.to_s ], state.fetch(:qualities).keys
        assert questions.keys.all? { |id| id.start_with?("quality_#{@quality.id}_") }
        response(questions, { "quality_#{@quality.id}_reinforces" => 0.90 })
      end
    end

    replacement = score_with(rating, http)

    assert_equal 2, http.requests.count
    key = "quality_#{retained_quality.id}_reinforces"
    assert_equal older.rating_quality_assessment.profile_origins.fetch(key), replacement.rating_quality_assessment.profile_origins.fetch(key)
    assert_equal({ @quality.id => 3, @other_quality.id => 5, retained_quality.id => 3 }, replacement.rating_qualities.pluck(:quality_id, :score).to_h)
    assert_equal rating.reload.current_rating_quality_set, score_with(rating, no_call_http)
  end

  test "no expressions produce baseline rows and an empty call history" do
    set = score_with(submit([]), no_call_http)

    assert_nil set.rating_quality_assessment.journal_judgment
    assert_empty set.rating_quality_assessment.profile_origins
    assert_equal({ @quality.id => 2, @other_quality.id => 2 }, set.rating_qualities.pluck(:quality_id, :score).to_h)
    assert_equal({ "rating_journal" => 0, "glutton_profile" => 0, "rating" => 2 },
      Ratings::QualityScoring::CountPreferenceEvidence.call(user_id: @user.id))
    other_user = Identity::UserGuest.create!
    assert_equal 0, Ratings::QualityScoring::CountPreferenceEvidence.call(user_id: other_user.id).values.sum

    @rating_film.revise_rating!(previous_rating_id: set.rating_id, value: "garbage")
    assert_equal 0, Ratings::QualityScoring::CountPreferenceEvidence.call(user_id: @user.id).values.sum
  end

  test "a film with no accepted qualities requires no assessment or request" do
    film = Registry::Film.create!(title: "Unclassified film")
    rating_film = Ratings::RatingFilm.create!(user: @user, film:)
    rating = rating_film.submit_rating!(value: Ratings::Rating::Values::BRILLIANT, notes: "A expression.")

    assert_nil score_with(rating, no_call_http)
    assert_empty rating.rating_quality_assessments
    assert_empty rating.rating_qualities
  end

  test "invalid responses and provider failures create no assessment or score rows" do
    rating = submit([ "Dread builds slowly." ])
    malformed_http = Http.new { |payload| response(payload.fetch("questions")).merge("answers" => {}) }
    failed = ratings_http { raise Net::ReadTimeout }

    assert_no_difference [ "Ratings::RatingQualityAssessment.count", "Ratings::RatingQuality.count" ] do
      assert_equal :invalid_response, assert_raises(Ratings::Errors::QualityAssessmentFailed) { score_with(rating, malformed_http) }.reason
      spans = capture_scoring_spans do
        assert_equal :timeout, assert_raises(Ratings::Errors::QualityAssessmentFailed) { score_with(rating, failed) }.reason
      end
      operation = spans.find { |span| span.name == "score-rating-qualities" }
      assert_equal OpenTelemetry::Trace::Status::ERROR, operation.status.code
      assert_equal "Ratings::Errors::QualityAssessmentFailed", operation.attributes.fetch("error.type")
    end
  end

  test "monitoring distinguishes compatible re-entry from a replacement on the same assessment" do
    rating = submit([])
    first = replacement = nil
    spans = capture_scoring_spans do
      first = score_with(rating, no_call_http)
      assert_equal first, score_with(rating, no_call_http)
      stub_const(Ratings::RatingQualityScores, :VERSION, "2") { replacement = score_with(rating, no_call_http) }
    end
    operations = spans.select { |span| span.name == "score-rating-qualities" }.map(&:attributes)
    assert_equal %w[scored already_scored scored], operations.pluck("outcome")
    assert_equal [ first.id, first.id, replacement.id ], operations.pluck("rating_quality_set.id")
    assert_equal [ first.rating_quality_assessment_id ], operations.pluck("rating_quality_assessment.id").uniq
    refute_equal first, replacement
  end

  test "unexpected native errors are private but local errors retain their identity" do
    rating = submit([ "Private notes." ])
    failure = assert_raises(Ratings::Errors::QualityAssessmentFailed) do
      score_with(rating, ratings_http { raise RuntimeError, "private provider response" })
    end
    assert_equal :unexpected_failure, failure.reason
    assert_nil failure.cause
    refute_includes failure.message, "private provider response"

    validator = Module.new do
      def self.valid?(*, **)
        raise KeyError, "local validation bug"
      end
    end
    stub_const(Foundation::AI::Compatibility, :SystemOneResponse, validator) do
      error = assert_raises(KeyError) { score_with(rating, ratings_http { |questions:, **| response(questions) }) }
      assert_equal "local validation bug", error.message
    end
    assert_empty rating.rating_quality_judgments
  end

  test "a revision while the provider runs prevents the old assessment from applying" do
    rating = submit([ "Dread builds slowly." ])
    http = ratings_http do |questions:, **|
      Ratings::RatingRecording::ReviseRating.call(user_id: @user.id, rating_film_id: @rating_film.id, previous_rating_id: rating.id,
        value: Ratings::Rating::Values::NOT_FOR_ME)
      response(questions)
    end

    spans = capture_scoring_spans do
      assert_equal :stale_rating, assert_raises(Ratings::Errors::QualityAssessmentFailed) { score_with(rating, http) }.reason
    end
    operation = spans.find { |span| span.name == "score-rating-qualities" }
    assert_equal "superseded", operation.attributes.fetch("outcome")
    assert_equal OpenTelemetry::Trace::Status::UNSET, operation.status.code
    refute operation.attributes.key?("error.type")

    native = spans.find { |span| span.name.start_with?("judgment ") }
    assert_equal operation.span_id, native.parent_span_id
    assert_equal 1, rating.rating_quality_assessments.count
    assert_empty rating.rating_qualities
  end

  test "the first completed application wins when assessments overlap" do
    rating = submit([ "Dread builds slowly." ])
    winner = nil
    other_http = ratings_http { |questions:, **| response(questions) }
    http = ratings_http do |questions:, **|
      winner = score_with(rating, other_http)
      response(questions, questions.keys.grep(/_reinforces\z/).index_with(0.99))
    end

    actual = score_with(rating, http)
    assert_equal winner, actual
    assert_equal winner, rating.rating_quality_sets.sole
    assert_equal 1, rating.rating_quality_judgments.count
    assert_equal({ @quality.id => 2, @other_quality.id => 2 }, winner.rating_qualities.pluck(:quality_id, :score).to_h)
  end

  test "a failed replacement rolls back members and head but retains the completed assessment" do
    rating = submit([ "A difficult film." ])
    previous = score_with(rating, ratings_http { |questions:, **| response(questions) })
    stub_const(Score::AssessRatingQualities, :VERSION, "2") do
      connection = Ratings::RatingQuality.connection
      connection.add_check_constraint(:rating_qualities, "quality_id <> #{@other_quality.id}",
        validate: false, name: "reject_second_quality_for_rollback_test")
      assert_no_difference [ "Ratings::RatingQualitySet.count", "Ratings::RatingQuality.count" ] do
        assert_raises(ActiveRecord::StatementInvalid) { score_with(rating, no_call_http) }
      end
      assert_equal previous, rating.reload.current_rating_quality_set
      pending = rating.rating_quality_assessments.order(:id).last
      assert_empty pending.rating_quality_sets
      connection.remove_check_constraint(:rating_qualities, name: "reject_second_quality_for_rollback_test")
      assert_equal pending, score_with(rating, no_call_http).rating_quality_assessment
      assert_equal 2, rating.rating_quality_assessments.count
    end
  end

  test "assessment tracing links provider usage to the assessment without exporting expressions or profiles" do
    rating = submit([ "Private expression for tracing test." ])
    add_profile_evidence(@user)
    revision = publish_profile
    http = Http.new { |payload| response(payload.fetch("questions")) }
    set = nil
    spans = capture_scoring_spans { set = score_with(rating, http) }
    root = spans.find { |span| span.name == "score-rating-qualities" }
    judgments = spans.select { |span| span.name.start_with?("judgment ") }
    assert_equal 2, judgments.size
    judgments.each do |generation|
      assert_equal root.span_id, generation.parent_span_id
      assert_equal root.trace_id, generation.trace_id
      assert_equal "jev-1.14.0", generation.attributes.fetch("gen_ai.request.model")
      assert_equal [ 10, 2 ], generation.attributes.values_at("gen_ai.usage.input_tokens", "gen_ai.usage.output_tokens")
    end
    proposal = set.rating_quality_assessment
    assert_equal proposal.id, root.attributes.fetch("rating_quality_assessment.id")
    batches = [ proposal.journal_judgment, proposal.profile_judgments.sole ]
    assert_equal %w[2 1], batches.map(&:inference_policy_version)
    assert_equal 2, http.requests.size
    batches.each do |batch|
      assert_equal root.trace_id.unpack1("H*"), batch.provenance.fetch("trace_id")
      assert_equal batch.provenance.fetch("business_operation_id"), root.attributes.fetch("glutton.ai.business_operation.id")
      assert_equal [ 10, 2 ], batch.provenance.values_at("input_tokens", "output_tokens")
      refute_includes batch.input.to_json, rating.notes
      refute_includes batch.input.to_json, revision.profile
    end
    assert_includes http.requests.first.body, "Private expression for tracing test."
    assert_includes http.requests.last.body, revision.profile
    refute_includes http.requests.last.body, revision.summary
    refute_includes spans.map(&:attributes).to_json, revision.profile
    refute_includes spans.map(&:attributes).to_json, "Private expression for tracing test."
    refute_includes spans.map(&:attributes).to_json, "synthetic-key"
  end

  private

  def capture_scoring_spans
    original_provider = OpenTelemetry.tracer_provider
    original_tracer = ActivityMonitoring.operation_tracer
    exporter = OpenTelemetry::SDK::Trace::Export::InMemorySpanExporter.new
    provider = OpenTelemetry::SDK::Trace::TracerProvider.new
    provider.add_span_processor(OpenTelemetry::SDK::Trace::Export::SimpleSpanProcessor.new(exporter))
    OpenTelemetry.tracer_provider = provider
    ActivityMonitoring.operation_tracer = provider.tracer(ActivityMonitoring::Scopes::OPERATIONS)

    yield
    exporter.finished_spans
  ensure
    ActivityMonitoring.operation_tracer = original_tracer
    OpenTelemetry.tracer_provider = original_provider
    provider&.shutdown
  end

  def publish_profile
    synthesizer = lambda do |input:, **|
      paragraph = {
        "anchor" => "The viewer enjoys slowly building dread.", "claim" => "Enjoys slowly building dread.",
        "explanation" => "The viewer described dread.",
        "citations" => profile_citations(input)
      }
      { "provider" => "stub", "model" => "stub", "usage" => { "input" => 0, "output" => 0 },
        "profile" => paragraph.fetch("anchor"), "summary" => "You enjoy a gradual sense of unease.", "conclusions" => [ paragraph ] }
    end
    refresh_with_profile_transport(user_id: @user.id, responder: profile_responder(synthesizer))
  end

  def submit(expressions)
    @rating_film.submit_rating!(value: Ratings::Rating::Values::BRILLIANT, notes: expressions.join("\n\n").presence)
  end

  def no_call_http
    ratings_http { flunk "Provider should not be called" }
  end

  def response(questions, probabilities = {})
    { "model" => "jev-1.14.0", "usage" => { "input_tokens" => 10, "output_tokens" => 2 },
      "answers" => questions.keys.to_h { |id| [ id, { "type" => "noul", "noul" => probabilities.fetch(id, 0.1) } ] } }
  end
end
