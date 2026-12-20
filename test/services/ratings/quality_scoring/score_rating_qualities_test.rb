require "test_helper"
require_relative "../../../support/ratings_evidence_stub"

require Rails.root.join("test/support/taste_profile_openai_stub")

class Ratings::ScoreRatingQualitiesTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include TasteProfileOpenaiStub
  include RatingsEvidenceStub

  setup do
    @film = Registry::Film.create!(title: "Assessed film")
    @user = Identity::UserGuest.create!
    @rating_film = Ratings::RatingFilm.create!(user: @user, film: @film)
    category = quality_categories(:tone)
    @quality, @other_quality = [ "Dread", "Isolation" ].map do |name|
      quality = category.qualities.create!(name:)
      Registry::FilmQuality.create!(film: @film, quality:)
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

    assessment = assess(rating, http)

    assert_equal 0.80, assessment.reload.output.fetch("minimum_support")
    assert_equal 10, requests.sole.fetch(:questions).size
    assert_equal [ :notes, :qualities ], requests.sole.fetch(:state).keys.sort
    assert_includes requests.sole.fetch(:questions).fetch("notes_#{rating.id}_quality_#{@quality.id}_reinforces").fetch("instructions"),
      "contribute to why the viewer liked the film"
    assert_equal [ rating.id ], assessment.output.fetch("decisions").first.fetch("supporting_rating_ids")
    assert_equal({ @quality.id => 5, @other_quality.id => 2 }, assessment.rating_qualities.pluck(:quality_id, :score).to_h)
    assert_nil assess(rating, no_call_http)
  end

  test "a film with 28 qualities and three expressions fits the Ratings request guard" do
    category = quality_categories(:tone)
    26.times do |index|
      quality = category.qualities.create!(name: "Additional quality #{index}",
        match_rule: "A sustained sense of unease that changes how the viewer interprets the setting.",
        not_sufficient: "An isolated surprise without an effect on the viewer’s sense of the setting.")
      Registry::FilmQuality.create!(film: @film, quality:)
    end
    rating = submit([ "Dread builds slowly.", "The sound stood out.", "I liked the atmosphere." ])
    http = Http.new { |payload| response(payload.fetch("questions")) }

    assessment = assess(rating, http)

    assert_equal 140, JSON.parse(http.requests.sole.body).fetch("questions").size
    assert_equal 28, assessment.rating_qualities.count
  end

  test "maximum-length multiline notes fit in one request" do
    category = quality_categories(:tone)
    26.times do |index|
      quality = category.qualities.create!(name: "Additional quality #{index}",
        match_rule: "A sustained sense of unease that changes how the viewer interprets the setting.",
        not_sufficient: "An isolated surprise without an effect on the viewer’s sense of the setting.")
      Registry::FilmQuality.create!(film: @film, quality:)
    end
    rating = submit([ "👻" * Ratings::Rating::MAX_NOTES_LENGTH ])
    http = Http.new do |payload|
      response(payload.fetch("questions")).merge("usage" => { "input_tokens" => JSON.generate(payload).bytesize / 2, "output_tokens" => 2 })
    end

    assessment = assess(rating, http)

    assert_equal 1, http.requests.size
    sent = http.requests.map { |request| JSON.parse(request.body) }
    assert_equal 140, sent.sum { |payload| payload.fetch("questions").size }
    assert_equal sent, assessment.input.pluck("request")
    assert_equal 28, assessment.rating_qualities.count
  end

  test "assesses only qualities without direct evidence against the captured profile" do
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

    assessment = assess(rating, http)

    assert_equal 2, phases.size
    assert_equal revision.id, assessment.output.dig("implicit_assessment", "profile_revision_id")
    assert_equal({ @quality.id => [ "rating_journal", 5 ], @other_quality.id => [ "glutton_profile", 3 ] },
      assessment.rating_qualities.pluck(:quality_id, :score_source, :score).to_h { |id, source, score| [ id, [ source, score ] ] })
    assert_nil assess(rating, no_call_http)
  end

  test "journal usage consumes the shared spending allocation before profile dispatch" do
    rating = submit([ "Dread builds slowly." ])
    add_profile_evidence(@user)
    publish_profile
    http = Http.new do |payload|
      assert payload.fetch("state").key?("notes")
      response(payload.fetch("questions")).deep_merge("usage" => { "input_tokens" => 476_190 })
    end

    assert_no_difference "Ratings::RatingQualityAssessment.count" do
      assert_equal :budget_exceeded, assert_raises(Ratings::Errors::QualityAssessmentFailed) { assess(rating, http) }.reason
    end
    assert_equal 1, http.requests.size
    journal, profile = Foundation::AI::Execution.where(user: @user).order(:started_at).to_a
    assert_equal journal.business_operation_id, profile.business_operation_id
    assert_equal "succeeded", journal.status
    assert_equal BigDecimal("0.01999998"), journal.attempts.sole.cost_usd
    assert_equal %w[rejected preflight], profile.values_at(:status, :failure_kind)
    assert_empty profile.attempts
  end

  test "a changed profile question policy reuses the journal for the same profile revision" do
    rating = submit([ "Dread builds slowly." ])
    add_profile_evidence(@user)
    revision = publish_profile
    policy = Ratings::QualityScoring::CheckProfileEvidence
    original_policy = policy.method(:question_policy)
    older_policy = original_policy.call.merge("minimum_support" => 0.85)
    policy.define_singleton_method(:question_policy) { older_policy }
    original = assess(rating, ratings_http { |questions:, **| response(questions) })
    policy.define_singleton_method(:question_policy, original_policy)

    assert_enqueued_with(job: Ratings::AssessRatingQualitiesJob, args: [ rating.id ]) do
      Ratings::QualityScoring::EnqueueRatingQualityReassessments.enqueue!
    end
    http = ratings_http do |questions:, phase:, **|
      assert_equal "assess-implicit-quality-evidence", phase
      response(questions, questions.keys.grep(/_reinforces\z/).index_with(0.80))
    end
    updated = assess(rating, http)

    assert_equal revision.id, updated.profile_revision_id
    assert_equal [ "assess-implicit-quality-evidence" ], updated.input.pluck("phase")
    assert_equal original.id, updated.inherited_journal_assessment_id
    assert_nil updated.output.dig("implicit_assessment", "source_evaluation_ids")
    assert_equal [ 2, 2 ], original.rating_qualities.pluck(:score)
    assert_equal [ 3, 3 ], updated.rating_qualities.pluck(:score)
    assert_nil assess(rating, no_call_http)
    assert_no_enqueued_jobs(only: Ratings::AssessRatingQualitiesJob) do
      Ratings::QualityScoring::EnqueueRatingQualityReassessments.enqueue!
    end
  ensure
    policy.define_singleton_method(:question_policy, original_policy) if original_policy
  end

  test "changing both policies reruns the journal and all unresolved profile questions" do
    rating = submit([ "The tension stayed with me." ])
    add_profile_evidence(@user)
    publish_profile
    policy = Ratings::QualityScoring::CheckProfileEvidence
    current_policy = policy.method(:question_policy)
    older_policy = current_policy.call.merge("minimum_support" => 0.85)
    policy.define_singleton_method(:question_policy) { older_policy }
    http = ratings_http do |questions:, phase:, **|
      supported = phase == "assess-explicit-quality-evidence" ? { "notes_#{rating.id}_quality_#{@quality.id}_reinforces" => 0.90 } : {}
      response(questions, supported)
    end
    stub_const(Ratings::QualityScoring::CheckJournalEvidence, :CURRENT_VERSION, "1") do
      assess(rating, http)
    end
    policy.define_singleton_method(:question_policy, current_policy)

    updated = assess(rating, http)

    assert_equal [ "assess-explicit-quality-evidence", "assess-implicit-quality-evidence" ], updated.input.pluck("phase")
    assert_nil updated.inherited_journal_assessment_id
    assert_nil updated.output.dig("implicit_assessment", "source_evaluation_ids")
    assert_equal [ @other_quality.id.to_s ], updated.input.last.dig("request", "state", "qualities").keys
  ensure
    policy.define_singleton_method(:question_policy, current_policy) if current_policy
  end

  test "profile reassessment preserves explicit judgments when the initial assessment publishes during JEV work" do
    rating = submit([ "Dread builds slowly." ])
    add_profile_evidence(@user)
    revision = publish_profile
    rating_id = rating.id
    initial = nil
    phases = []
    http = ratings_http do |state:, questions:, phase:|
      phases << phase
      if phase == "assess-explicit-quality-evidence"
        initial_http = ratings_http(&lambda do |questions:, **|
          response(questions, { "notes_#{rating_id}_quality_#{@quality.id}_reinforces" => 0.99 })
        end)
        # Record an initial assessment that started before the profile was published.
        initial_assessment = with_typesafe_http(initial_http) do
          judgment_session = Ratings::QualityScoring::EvidenceJudgmentSession.new(user: @user)
          Ratings::QualityScoring::AssessRatingQualities.new(notes: state.fetch(:notes),
            qualities: state.fetch(:qualities), rating_value: rating.value, profile_revision_id: nil, profile: nil, trace_id: nil).call(judgment_session:)
        end
        initial = Ratings::RatingQualityAssessment.record!(rating:, assessment: initial_assessment)
        rating.apply_quality_assessment!(assessment: initial)
        response(questions, { "notes_#{rating_id}_quality_#{@other_quality.id}_reinforces" => 0.99 })
      else
        response(questions, questions.keys.grep(/_reinforces\z/).index_with(0.99))
      end
    end

    result = assess(rating, http)

    assert_equal [ "assess-explicit-quality-evidence", "assess-implicit-quality-evidence", "assess-implicit-quality-evidence" ], phases
    assert_equal revision.id, result.profile_revision_id
    assert_equal initial.id, result.output.fetch("explicit_source_evaluation_id")
    assert_nil result.output.fetch("usage")
    assert_equal [ "assess_journal_evidence", "assess_profile_evidence", "assess_profile_evidence" ],
      Foundation::AI::Execution.where(user: @user, business_operation_id: result.output.fetch("business_operation_id"))
        .order(:started_at).pluck(:specialist_operation)
    assert_equal({ @quality.id => 5, @other_quality.id => 3 }, result.rating_qualities.pluck(:quality_id, :score).to_h)
    assert_equal({ @quality.id => 5, @other_quality.id => 2 }, initial.rating_qualities.pluck(:quality_id, :score).to_h)
  end

  test "a newer cleared revision replaces an older applied profile and preserves score history" do
    previous = submit([ "Dread builds slowly." ])
    add_profile_evidence(@user)
    revision = publish_profile
    rating = @rating_film.revise_rating!(previous_rating_id: previous.id, value: Ratings::Rating::Values::NOT_FOR_ME)
    http = ratings_http do |state:, questions:, phase:|
      assert_equal "assess-implicit-quality-evidence", phase
      assert_equal revision.profile, state.fetch(:taste_profile)
      cleared = publish_profile
      assert_empty cleared.profile
      response(questions, { "quality_#{@quality.id}_reinforces" => 0.80, "quality_#{@other_quality.id}_reinforces" => 0.79 })
    end

    assessment = assess(rating, http)

    assert_equal revision.id, assessment.output.dig("implicit_assessment", "profile_revision_id")
    assert_equal({ @quality.id => -3, @other_quality.id => -1 }, assessment.rating_qualities.pluck(:quality_id, :score).to_h)

    next_evaluation = assess(rating, no_call_http)
    assert_empty next_evaluation.output.dig("implicit_assessment", "calls")
    assert_equal [ -1, -1 ], next_evaluation.rating_qualities.pluck(:score)
    assert_equal [ -3, -1 ], assessment.rating_qualities.order(:quality_id).pluck(:score)
    assert_nil assess(rating, no_call_http)

    older_assessment = Struct.new(:result, :input).new(assessment.output, [])
    older_assessment = Ratings::RatingQualityAssessment.record!(rating:, assessment: older_assessment)
    assert_no_difference "Ratings::RatingQuality.count" do
      assert_nil rating.apply_quality_assessment!(assessment: older_assessment)
    end
  end

  test "an older assessment finishing last cannot publish over a newer profile revision" do
    previous = submit([ "Dread builds slowly." ])
    add_profile_evidence(@user)
    publish_profile
    rating = @rating_film.revise_rating!(previous_rating_id: previous.id, value: Ratings::Rating::Values::BRILLIANT)
    newer_assessment = nil
    http = ratings_http do |questions:, **|
      cleared = publish_profile
      newer_assessment = assess(rating, no_call_http)
      assert_equal cleared.id, newer_assessment.output.dig("implicit_assessment", "profile_revision_id")
      response(questions, questions.keys.grep(/_reinforces\z/).index_with(0.99))
    end

    result = assess(rating, http)

    assert_nil result
    assert_equal newer_assessment, rating.rating_quality_assessments.sole
    assert_equal [ 2, 2 ], newer_assessment.rating_qualities.pluck(:score)
  end

  test "a direct exception outweighs execution criticism and conflicting direct judgments fall back to profile" do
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

    assessment = assess(rating, http)

    assert_equal({ @quality.id => 5, @other_quality.id => 0 }, assessment.rating_qualities.pluck(:quality_id, :score).to_h)
    assert_equal({ "rating_journal" => 1, "glutton_profile" => 1, "rating" => 0 },
      Ratings::QualityScoring::CountPreferenceEvidence.call(user_id: @user.id))
  end

  test "execution praise provides an inferred uplift and a direct exclusion overrides profile evidence" do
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

    assessment = assess(rating, http)

    assert_equal({ @quality.id => [ "rating_journal", 3 ], @other_quality.id => [ "rating_journal", 0 ] },
      assessment.rating_qualities.pluck(:quality_id, :score_source, :score).to_h { |id, source, score| [ id, [ source, score ] ] })
    assert_equal({ "rating_journal" => 2, "glutton_profile" => 0, "rating" => 0 },
      Ratings::QualityScoring::CountPreferenceEvidence.call(user_id: @user.id))
  end

  test "the database supplies score sources on inserts from a worker writing only classifications" do
    baseline_quality = quality_categories(:tone).qualities.create!(name: "Bleakness")
    Registry::FilmQuality.create!(film: @film, quality: baseline_quality)
    rating = submit([ "The practical effects were great." ])
    add_profile_evidence(@user)
    publish_profile
    http = ratings_http do |questions:, phase:, **|
      supported = if phase == "assess-explicit-quality-evidence"
        "notes_#{rating.id}_quality_#{@quality.id}_praises_execution"
      else
        "quality_#{@other_quality.id}_reinforces"
      end
      response(questions, { supported => 0.95 })
    end
    applied = assess(rating, http)
    assessment = Struct.new(:input, :result).new(applied.input, applied.output)
    legacy_evaluation = Ratings::RatingQualityAssessment.record!(rating:, assessment:)
    legacy_evaluation.rating_qualities.insert_all!(applied.rating_qualities.map do |quality_score|
      { rating_id: rating.id, quality_id: quality_score.quality_id,
        classification: quality_score.classification, score: quality_score.score }
    end)

    sources = { @quality.id => "rating_journal", @other_quality.id => "glutton_profile", baseline_quality.id => "rating" }
    assert_equal sources, legacy_evaluation.rating_qualities.pluck(:quality_id, :score_source).to_h

    legacy_evaluation.rating_qualities.update_all(score_source: nil)
    assert_equal sources, legacy_evaluation.rating_qualities.pluck(:quality_id, :score_source).to_h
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

    assessment = assess(rating, http)

    assert_equal({ @quality.id => -5, @other_quality.id => 0 }, assessment.rating_qualities.pluck(:quality_id, :score).to_h)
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

    assessment = assess(rating, http)

    assert_equal({ @quality.id => 3, @other_quality.id => 0 }, assessment.rating_qualities.pluck(:quality_id, :score).to_h)
    assert_equal({ "rating_journal" => 2, "glutton_profile" => 0, "rating" => 0 },
      Ratings::QualityScoring::CountPreferenceEvidence.call(user_id: @user.id))
  end

  test "a changed journal policy reassesses notes for the same profile and preserves scores if the provider fails" do
    previous = submit([ "I wanted more of the dreadful atmosphere." ])
    add_profile_evidence(@user)
    profile = publish_profile
    rating = @rating_film.revise_rating!(previous_rating_id: previous.id, value: "not_for_me", notes: previous.notes)
    http = ratings_http do |questions:, phase:, **|
      probabilities = if phase == "assess-explicit-quality-evidence"
        { "notes_#{rating.id}_quality_#{@quality.id}_praises_execution" => 0.90 }
      else
        {}
      end
      response(questions, probabilities)
    end
    older = stub_const(Ratings::QualityScoring::CheckJournalEvidence, :CURRENT_VERSION, "1") do
      assess(rating, http)
    end
    assert_equal profile.id, older.profile_revision_id
    assert_equal [ -1, -1 ], older.rating_qualities.pluck(:score)

    failed = ratings_http { raise Net::ReadTimeout }
    assert_raises Ratings::Errors::QualityAssessmentFailed do
      assess(rating, failed)
    end
    assert_equal older, rating.rating_quality_assessments.sole

    replacement = assess(rating, http)
    assert_equal profile.id, replacement.profile_revision_id
    assert_equal [ "assess-explicit-quality-evidence" ], replacement.input.pluck("phase")
    assert_nil replacement.inherited_journal_assessment_id
    assert_equal({ @other_quality.id.to_s => older.id }, replacement.output.dig("implicit_assessment", "source_evaluation_ids"))
    assert_nil replacement.output.dig("implicit_assessment", "usage")
    assert_equal "assess_journal_evidence",
      Foundation::AI::Execution.where(business_operation_id: replacement.output.fetch("business_operation_id")).sole.specialist_operation
    assert_equal({ @quality.id => 3, @other_quality.id => -1 }, replacement.rating_qualities.pluck(:quality_id, :score).to_h)
    assert_equal [ -1, -1 ], older.rating_qualities.pluck(:score)
    assert_nil assess(rating, no_call_http)
  end

  test "a changed journal policy queries the profile only for newly unresolved qualities" do
    retained_quality = quality_categories(:tone).qualities.create!(name: "Bleakness")
    Registry::FilmQuality.create!(film: @film, quality: retained_quality)
    rating = submit([ "The atmosphere and isolation stood out." ])
    add_profile_evidence(@user)
    publish_profile
    old_http = ratings_http do |questions:, phase:, **|
      supported = if phase == "assess-explicit-quality-evidence"
        "notes_#{rating.id}_quality_#{@quality.id}_reinforces"
      else
        "quality_#{retained_quality.id}_reinforces"
      end
      response(questions, { supported => 0.90 })
    end
    older = stub_const(Ratings::QualityScoring::CheckJournalEvidence, :CURRENT_VERSION, "1") do
      assess(rating, old_http)
    end
    http = ratings_http do |questions:, phase:, state:|
      if phase == "assess-explicit-quality-evidence"
        response(questions, { "notes_#{rating.id}_quality_#{@other_quality.id}_reinforces" => 0.90 })
      else
        assert_equal [ @quality.id.to_s ], state.fetch(:qualities).keys
        assert questions.keys.all? { |id| id.start_with?("quality_#{@quality.id}_") }
        response(questions, { "quality_#{@quality.id}_reinforces" => 0.90 })
      end
    end

    replacement = assess(rating, http)

    assert_equal [ "assess-explicit-quality-evidence", "assess-implicit-quality-evidence" ], replacement.input.pluck("phase")
    assert_equal({ retained_quality.id.to_s => older.id }, replacement.output.dig("implicit_assessment", "source_evaluation_ids"))
    assert_equal({ @quality.id => 3, @other_quality.id => 5, retained_quality.id => 3 }, replacement.rating_qualities.pluck(:quality_id, :score).to_h)
    assert_nil assess(rating, no_call_http)
  end

  test "no expressions produce baseline rows and an empty call history" do
    assessment = assess(submit([]), no_call_http)

    assert_empty assessment.input
    assert_empty assessment.output.fetch("calls")
    refute Foundation::AI::Execution.exists?(business_operation_id: assessment.output.fetch("business_operation_id"))
    assert_equal({ @quality.id => 2, @other_quality.id => 2 }, assessment.rating_qualities.pluck(:quality_id, :score).to_h)
    assert_equal({ "rating_journal" => 0, "glutton_profile" => 0, "rating" => 2 },
      Ratings::QualityScoring::CountPreferenceEvidence.call(user_id: @user.id))
    other_user = Identity::UserGuest.create!
    assert_equal 0, Ratings::QualityScoring::CountPreferenceEvidence.call(user_id: other_user.id).values.sum

    @rating_film.revise_rating!(previous_rating_id: assessment.rating_id, value: "garbage")
    assert_equal 0, Ratings::QualityScoring::CountPreferenceEvidence.call(user_id: @user.id).values.sum
  end

  test "a film with no accepted qualities requires no assessment or request" do
    film = Registry::Film.create!(title: "Unclassified film")
    rating_film = Ratings::RatingFilm.create!(user: @user, film:)
    rating = rating_film.submit_rating!(value: Ratings::Rating::Values::BRILLIANT, notes: "A expression.")

    assert_nil assess(rating, no_call_http)
    assert_empty rating.rating_quality_assessments
    assert_empty rating.rating_qualities
  end

  test "invalid responses and provider failures create no assessment or score rows" do
    rating = submit([ "Dread builds slowly." ])
    malformed_http = Http.new { |payload| response(payload.fetch("questions")).merge("answers" => {}) }
    failed = ratings_http { raise Net::ReadTimeout }

    assert_no_difference [ "Ratings::RatingQualityAssessment.count", "Ratings::RatingQuality.count" ] do
      assert_equal :invalid_response, assert_raises(Ratings::Errors::QualityAssessmentFailed) { assess(rating, malformed_http) }.reason
      spans = capture_scoring_spans do
        assert_equal :timeout, assert_raises(Ratings::Errors::QualityAssessmentFailed) { assess(rating, failed) }.reason
      end
      operation = spans.find { |span| span.name == "assess-rating-qualities" }
      assert_equal OpenTelemetry::Trace::Status::ERROR, operation.status.code
      assert_equal "Ratings::Errors::QualityAssessmentFailed", operation.attributes.fetch("error.type")
    end
  end

  test "a revision while the provider runs prevents the old assessment from applying" do
    rating = submit([ "Dread builds slowly." ])
    http = ratings_http do |questions:, **|
      Ratings::RatingRecording::ReviseRating.call(user_id: @user.id, rating_film_id: @rating_film.id, previous_rating_id: rating.id,
        value: Ratings::Rating::Values::NOT_FOR_ME)
      response(questions)
    end

    spans = capture_scoring_spans do
      assert_equal :stale_rating, assert_raises(Ratings::Errors::QualityAssessmentFailed) { assess(rating, http) }.reason
    end
    operation = spans.find { |span| span.name == "assess-rating-qualities" }
    assert_equal "superseded", operation.attributes.fetch("outcome")
    assert_equal OpenTelemetry::Trace::Status::UNSET, operation.status.code
    refute operation.attributes.key?("error.type")

    execution = Foundation::AI::Execution.where(user: @user).sole
    assert_equal execution.business_operation_id, operation.attributes.fetch("glutton.ai.business_operation.id")
    assert_equal "succeeded", execution.status
    assert_equal "responded", execution.attempts.sole.delivery
    assert_empty rating.rating_quality_assessments
    assert_empty rating.rating_qualities
  end

  test "the first completed application wins when assessments overlap" do
    rating = submit([ "Dread builds slowly." ])
    winner = nil
    other_http = ratings_http { |questions:, **| response(questions) }
    http = ratings_http do |questions:, **|
      winner = assess(rating, other_http)
      response(questions, questions.keys.grep(/_reinforces\z/).index_with(0.99))
    end

    actual = assess(rating, http)
    assert_nil actual
    assert_equal winner, rating.rating_quality_assessments.sole
    assert_equal({ @quality.id => 2, @other_quality.id => 2 }, winner.rating_qualities.pluck(:quality_id, :score).to_h)
  end

  test "a storage failure on the second score rolls back the assessment and first score" do
    rating = submit([])
    Ratings::RatingQuality.with_connection do |connection|
      connection.add_check_constraint(:rating_qualities,
        "quality_id <> #{@other_quality.id}", name: "reject_second_quality_for_rollback_test")
    end

    assert_no_difference [ "Ratings::RatingQualityAssessment.count", "Ratings::RatingQuality.count" ] do
      assert_raises(ActiveRecord::StatementInvalid) { assess(rating, no_call_http) }
    end
  end

  test "assessment tracing links provider usage to the assessment without exporting expressions or profiles" do
    rating = submit([ "Private expression for tracing test." ])
    add_profile_evidence(@user)
    revision = publish_profile
    http = Http.new { |payload| response(payload.fetch("questions")) }
    assessment = nil
    spans = capture_scoring_spans { assessment = assess(rating, http) }
    root = spans.find { |span| span.name == "assess-rating-qualities" }
    executions = Foundation::AI::Execution.where(business_operation_id: assessment.output.fetch("business_operation_id")).order(:started_at)
    assert_equal %w[assess_journal_evidence assess_profile_evidence], executions.pluck(:specialist_operation)
    assert_equal [ @user.id, @user.id ], executions.pluck(:user_id)
    executions.each do |execution|
      generation = spans.find { |span| span.attributes&.fetch("glutton.ai.execution.id", nil) == execution.id }
      assert_equal root.span_id, generation.parent_span_id
      assert_equal root.trace_id, generation.trace_id
      assert_equal execution.specialist, generation.attributes.fetch("glutton.ai.specialist")
      assert_equal execution.specialist_operation, generation.attributes.fetch("glutton.ai.specialist.operation")
      assert_equal "jev-1.14.0", generation.attributes.fetch("gen_ai.request.model")
      assert_equal "jev-1.14.0", generation.attributes.fetch("gen_ai.response.model")
      assert_equal [ 10, 2 ], generation.attributes.values_at("gen_ai.usage.input_tokens", "gen_ai.usage.output_tokens")
      assert_equal [ "succeeded", "responded", 10, 2, BigDecimal("0.00000042"), "estimated" ],
        execution.attempts.sole.values_at(:status, :delivery, :input_tokens, :output_tokens, :cost_usd, :cost_source)
      refute Foundation::AI::ExecutionContent.exists?(execution:)
    end
    assert_equal root.trace_id.unpack1("H*"), assessment.output.fetch("trace_id")
    assert_equal assessment.id, root.attributes.fetch("rating_quality_assessment.id")
    assert_equal assessment.output.fetch("business_operation_id"), root.attributes.fetch("glutton.ai.business_operation.id")
    assert_equal "2", assessment.output.dig("question_policy", "version")
    assert_equal "1", assessment.output.dig("implicit_assessment", "question_policy", "version")
    assert_equal 2, http.requests.size
    assert_equal http.requests.map { |request| JSON.parse(request.body) }, assessment.input.pluck("request")
    assert_equal assessment.input.pluck("phase"), assessment.output.fetch("provider_responses").pluck("phase")
    assert_equal http.requests.map { |request| response(JSON.parse(request.body).fetch("questions")) },
      assessment.output.fetch("provider_responses").pluck("response")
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
    Ratings::TasteProfiling::RefreshTasteProfile.call(user_id: @user.id, client: taste_profile_openai_stub(synthesizer), tracer_provider: nil)
  end

  def submit(expressions)
    @rating_film.submit_rating!(value: Ratings::Rating::Values::BRILLIANT, notes: expressions.join("\n\n").presence)
  end

  def assess(rating, http)
    score_with(rating, http)
  end

  def no_call_http
    ratings_http { flunk "Provider should not be called" }
  end

  def response(questions, probabilities = {})
    { "model" => "jev-1.14.0", "usage" => { "input_tokens" => 10, "output_tokens" => 2 },
      "answers" => questions.keys.to_h { |id| [ id, { "type" => "noul", "noul" => probabilities.fetch(id, 0.1) } ] } }
  end
end
