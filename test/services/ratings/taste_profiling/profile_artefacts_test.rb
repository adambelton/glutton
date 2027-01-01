require "test_helper"
require Rails.root.join("test/support/taste_profile_transport_stub")

class Ratings::ProfileArtefactsTest < ActiveSupport::TestCase
  include TasteProfileTransportStub
  include ActiveJob::TestHelper

  Refresh = Ratings::TasteProfiling::RefreshTasteProfile
  Scoring = Ratings::ScoreRatingQualitiesForUserJob
  Request = Ratings::RatingQualityScoringRequest

  setup do
    @viewer = Identity::UserGuest.create!
    @first = add_profile_evidence(@viewer, notes: "👻 I loved the silences.")
    @second = add_profile_evidence(@viewer, notes: "The pauses held my attention.")
    @calls = []
    install_profile_transport(&profile_responder(method(:answer)))
  end

  test "observation establishes no processing baseline until an eligible refresh, then reuses and advances it" do
    parent = Ratings::TasteProfile.create!(user: @viewer)
    references = [ @first, @second ].map do |rating|
      { rating_id: rating.id, film_id: rating.rating_film.film_id, film_title: "Saved title", film_release_date: "1981-01-01" }
    end
    citation = { rating_id: @first.id, start_offset: 14, end_offset: 22 }
    observed = parent.revisions.create!(profile: "Earlier claim.", journal_references: references,
      annotations: [ { claim: "Earlier claim", explanation: "Earlier reasons", end_offset: 14, citations: [ citation ] } ])
    original = Ratings::TasteProfiling::ViewTasteProfile.inspect_saved(user_id: @viewer.id).fetch(:claims).sole
    assert_equal [ @first.id, "Saved title", Date.new(1981, 1, 1), "silences" ],
      original.fetch(:citations).sole.values_at(:rating_id, :title, :release_date, :quote)
    assert_nil observed.taste_profile_inference
    assert_empty parent.inferences
    assert_empty @calls

    unavailable_queue = Class.new do
      def self.enqueue!(**)
        raise ActiveJob::EnqueueError
      end
    end
    stub_const(Ratings, :ScoreRatingQualitiesForUserJob, unavailable_queue) do
      assert_raises(ActiveJob::EnqueueError) { refresh }
    end
    assert_equal observed, parent.current_revision
    assert_empty Request.all
    candidate = parent.inferences.sole
    first = refresh
    assert_equal candidate, first.taste_profile_inference
    assert_nil @calls.sole.fetch("previous_profile")
    assert_equal [ @first.id, @second.id ], @calls.sole.fetch("note_changes").pluck("after_rating_id")
    assert_nil first.taste_profile_inference.basis_inference_id
    assert_equal first, Request.sole.taste_profile_revision
    assert_equal observed, parent.revisions.order(:id).first
    @first.rating_film.revise_rating!(previous_rating_id: @first.id, value: "pretty_good", notes: @first.notes)
    assert_no_enqueued_jobs only: Scoring do
      assert_equal first, refresh
    end
    assert_equal [ 1, 1, 2 ], [ @calls.size, parent.inferences.count, parent.revisions.count ]
    assert_equal @first.notes, observed.reload.evidence.first.fetch("text")
    add_profile_evidence(@viewer, notes: "A slow build worked.")
    next_revision = refresh
    assert_equal 2, @calls.size
    assert_equal first.profile, @calls.last.dig("previous_profile", "narrative")
    assert_equal 1, @calls.last.fetch("note_changes").size
    assert_equal first.taste_profile_inference, next_revision.taste_profile_inference.basis_inference
  end

  test "publication normalises the preview while retaining the original specialist summary" do
    first = refresh
    assert_equal first.summary, first.taste_profile_inference.result.fetch("summary")
    add_profile_evidence(@viewer)
    install_profile_transport(&profile_responder(lambda do |input:, **|
      answer(input:).merge("summary" => "  Edited preview.  ")
    end))
    changed = refresh
    assert_equal "Edited preview.", changed.summary
    assert_equal "  Edited preview.  ", changed.taste_profile_inference.result.fetch("summary")
  end

  test "an identical submission keeps originating references and independent rating scoring" do
    original = refresh
    old_citations = original.annotations.sole.fetch("citations")
    pending = Request.sole
    replacement = Ratings::RatingRecording::ReviseRating.call(user_id: @viewer.id, rating_film_id: @first.rating_film_id,
      previous_rating_id: @first.id, value: "pretty_good", notes: @first.notes)
    assert_enqueued_with(job: Ratings::ScoreRatingQualitiesJob, args: [ replacement.id ])
    assert_no_enqueued_jobs only: Scoring do
      assert_equal original, refresh
    end
    assert_equal [ 1, 1, 1 ], [ @calls.size, profile.inferences.count, profile.revisions.count ]
    assert_equal old_citations, profile.current_revision.annotations.sole.fetch("citations")
    assert_includes old_citations.pluck("rating_id"), @first.id
    assert_equal pending, Request.sole
  end

  test "processing-only reconciliation reuses an incremental inference and remaps its citations" do
    basis = refresh
    add_profile_evidence(@viewer, notes: "The long takes were eerie.")
    current = refresh
    inference = current.taste_profile_inference
    assert_equal basis.taste_profile_inference, inference.basis_inference
    assert_equal 1, @calls.last.fetch("note_changes").size
    original_evidence = Refresh::JournalEvidence.capture(user_id: @viewer.id)
    previous = Refresh::BuildTasteProfileSynthesis.new(inference:, evidence: original_evidence).call
    replacement = @first.rating_film.revise_rating!(previous_rating_id: @first.id, value: "pretty_good", notes: @first.notes)
    Ratings::TasteProfileRefreshRequest.find_by!(user: @viewer).acknowledge!

    stub_const(Refresh::BuildTasteProfileSynthesis, :VERSION, "2") do
      reconcile = Ratings::TasteProfiling::ReconcileProfilePolicies
      assert_equal 0, reconcile.enqueue!(scope: "inference").fetch(:eligible)
      assert_enqueued_with(job: Ratings::RefreshTasteProfileJob) do
        assert_equal 1, reconcile.enqueue!(scope: "processing").fetch(:eligible)
      end
      assert_no_difference "Ratings::TasteProfileRefreshRequest.count" do
        assert_enqueued_jobs 1, only: Scoring do
          Ratings::RefreshTasteProfileJob.perform_now(@viewer.id, manual: false)
          Ratings::RefreshTasteProfileJob.perform_now(@viewer.id, manual: false)
        end
      end
      replacement_revision = profile.current_revision
      assert_equal 2, @calls.size
      assert_equal inference, replacement_revision.taste_profile_inference
      assert_equal "2", replacement_revision.processing_policy_version
      replacement_revision.journal_references.each do |reference|
        assert_empty reference.keys - %w[rating_id film_id film_title film_release_date]
      end
      assert_includes replacement_revision.annotations.sole.fetch("citations").pluck("rating_id"), replacement.id
      assert_includes current.annotations.sole.fetch("citations").pluck("rating_id"), @first.id
      assert_equal 3, profile.revisions.count
      assert_equal 0, reconcile.enqueue!(scope: "processing").fetch(:eligible)
      assert_stale(previous, original_evidence)
    end
  end

  test "an invoked refresh detects changed film context without any journal changes" do
    film = @first.rating_film.film
    original = refresh
    assert_no_enqueued_jobs only: Ratings::RefreshTasteProfileJob do
      change_source(film, title: "Changed title")
    end
    assert_equal original, profile.current_revision
    replacement = refresh
    refute_equal original, replacement
    assert_equal 2, @calls.size
    assert_includes @calls.last.fetch("note_changes").pluck("film_title"), "Changed title"
    assert_equal replacement, refresh
    assert_equal 2, @calls.size
  end

  test "a change to context during inference prevents stale publication" do
    original = refresh
    film = @first.rating_film.film
    add_profile_evidence(@viewer, notes: "The soundtrack faded away.")
    install_profile_transport(&profile_responder(lambda do |input:, **|
      change_source(film, title: "Newer title")
      answer(input:)
    end))
    error = assert_raises(Ratings::Errors::TasteProfileRefreshFailed) { refresh }
    assert_equal :stale_inputs, error.reason
    assert_equal original, profile.current_revision
    assert_equal 2, profile.inferences.count
  end

  test "an admitted increment supplies changed film context even for a previously cited unchanged journal" do
    add_profile_evidence(@viewer, notes: "I liked the stillness.")
    original = refresh
    change_source(@first.rating_film.film, title: "Corrected title")
    added = add_profile_evidence(@viewer, notes: "The silence worked.")
    updated = refresh

    assert_equal original.taste_profile_inference, updated.taste_profile_inference.basis_inference
    changes = @calls.last.fetch("note_changes").index_by { |change| change.fetch("after_rating_id") }
    assert_equal [ @first.id, added.id ], changes.keys.sort
    assert_equal [ "Corrected title", @first.notes, @first.notes ], changes.fetch(@first.id).values_at("film_title", "before", "after")
    assert_equal 2, @calls.size
  end

  test "a better matching historical inference takes precedence over a more recent edit" do
    original = refresh
    edit = @first.rating_film.revise_rating!(previous_rating_id: @first.id, value: @first.value, notes: "The ending dragged.")
    refresh
    @first.rating_film.revise_rating!(previous_rating_id: edit.id, value: @first.value, notes: @first.notes)
    added = add_profile_evidence(@viewer, notes: "The long pauses worked.")
    updated = refresh

    assert_equal original.taste_profile_inference, updated.taste_profile_inference.basis_inference
    assert_equal [ added.id ], @calls.last.fetch("note_changes").pluck("after_rating_id")
    assert_equal 3, @calls.size
  end

  test "release date changes do not invalidate a running result" do
    film = @first.rating_film.film
    install_profile_transport(&profile_responder(lambda do |input:, **|
      change_source(film, title: film.title, date: Date.new(1980, 1, 1))
      answer(input:)
    end))
    original = refresh
    assert_equal original, refresh
    assert_equal 1, @calls.size
  end

  test "a live candidate advances past an intervening head and old evidence cannot regress it" do
    original = refresh
    original_evidence = Refresh::JournalEvidence.capture(user_id: @viewer.id)
    previous = Refresh::BuildTasteProfileSynthesis.new(inference: original.taste_profile_inference, evidence: original_evidence).call
    add_profile_evidence(@viewer, notes: "Another note.")
    evidence = Refresh::JournalEvidence.capture(user_id: @viewer.id)
    inference = Refresh::ObtainTasteProfileInference.new(user_id: @viewer.id, evidence:)
      .call(business_operation_id: SecureRandom.uuid, context: nil)
    candidate = Refresh::BuildTasteProfileSynthesis.new(inference:, evidence:).call
    intervening = stub_const(Refresh::BuildTasteProfileSynthesis, :VERSION, "old") { refresh }
    refute_equal original, intervening
    assert_enqueued_jobs 1, only: Scoring do
      latest = Refresh::PublishTasteProfile.call(user_id: @viewer.id, synthesis: candidate, evidence:)
      assert_equal inference, latest.taste_profile_inference
      assert_equal latest, Refresh::PublishTasteProfile.call(user_id: @viewer.id, synthesis: candidate, evidence:)
      assert_stale(previous, original_evidence)
      assert_equal latest, profile.current_revision
    end
  end

  test "request failure and enqueue failure preserve the same unpublished work and previous authority" do
    original = refresh
    add_profile_evidence(@viewer, notes: "Uneasy silence.")
    unavailable = Class.new do
      def self.mark_pending!(**)
        raise ActiveRecord::StatementInvalid
      end
    end
    stub_const(Ratings, :RatingQualityScoringRequest, unavailable) do
      assert_raises(ActiveRecord::StatementInvalid) { refresh }
    end
    assert_equal original, profile.current_revision
    assert_equal original, Request.sole.taste_profile_revision
    candidate = profile.inferences.where.not(id: original.taste_profile_inference_id).sole
    unavailable_queue = Class.new do
      def self.enqueue!(**)
        raise ActiveJob::EnqueueError
      end
    end
    stub_const(Ratings, :ScoreRatingQualitiesForUserJob, unavailable_queue) do
      assert_raises(ActiveJob::EnqueueError) { refresh }
    end
    assert_equal original, profile.current_revision
    assert_equal original, Request.sole.taste_profile_revision
    assert_enqueued_jobs 1, only: Scoring do
      assert_equal candidate, refresh.taste_profile_inference
    end
    assert_equal 2, @calls.size
  end

  test "same-profile storage links and publication reject a different viewer" do
    other = Identity::UserGuest.create!
    other_profile = Ratings::TasteProfile.create!(user: other)
    current = refresh
    inference = current.taste_profile_inference
    evidence = Refresh::JournalEvidence.capture(user_id: @viewer.id)
    synthesis = Refresh::BuildTasteProfileSynthesis.new(evidence:, inference:).call
    assert_raises(Ratings::Errors::TasteProfileRefreshFailed) do
      Refresh::PublishTasteProfile.call(user_id: other.id, synthesis:, evidence:)
    end

    # Storage contract only. Both composite keys reject otherwise valid foreign IDs.
    assert_raises(ActiveRecord::InvalidForeignKey) do
      Ratings::TasteProfile.transaction(requires_new: true) do
        other_profile.revisions.create!(taste_profile_inference: inference, processing_policy_version: "1",
          annotations: [], journal_references: current.journal_references, profile: current.profile, summary: current.summary)
      end
    end
    assert_raises(ActiveRecord::InvalidForeignKey) do
      Ratings::TasteProfile.transaction(requires_new: true) do
        other_profile.inferences.create!(basis_inference: inference, inference_policy_version: "2",
          evidence: inference.evidence, result: inference.result, model: inference.model,
          provenance: inference.provenance.merge("basis" => {}))
      end
    end
    assert_nil other_profile.current_revision
  end

  test "returning to an earlier journal reuses the inference with a fresh acceptance" do
    first = refresh
    changed = @first.rating_film.revise_rating!(previous_rating_id: @first.id, value: @first.value, notes: "The ending dragged.")
    second = refresh
    restored = @first.rating_film.revise_rating!(previous_rating_id: changed.id, value: @first.value, notes: @first.notes)
    third = refresh

    assert_equal 2, @calls.size
    assert_equal first.taste_profile_inference, third.taste_profile_inference
    assert_equal [ first.id, second.id, third.id ], profile.revisions.order(:id).ids
    assert_includes third.annotations.sole.fetch("citations").pluck("rating_id"), restored.id
    assert_includes first.annotations.sole.fetch("citations").pluck("rating_id"), @first.id
  end

  test "a competing synthesis with different conclusions cannot displace equivalent accepted coverage" do
    current = refresh
    inference = current.taste_profile_inference
    other = profile.inferences.create!(evidence: inference.evidence, model: inference.model,
      inference_policy_version: inference.inference_policy_version, provenance: inference.provenance.merge("business_operation_id" => SecureRandom.uuid),
      result: inference.result.merge("summary" => "Another valid summary."))
    evidence = Refresh::JournalEvidence.capture(user_id: @viewer.id)
    conflicting = Refresh::BuildTasteProfileSynthesis.new(inference: other, evidence:).call
    assert_no_enqueued_jobs only: Scoring do
      assert_stale(conflicting, evidence)
      assert_equal current, refresh
    end
    assert_equal current, profile.revisions.sole
    assert_equal 1, @calls.size
  end

  test "valid unpublished inference supplies narrative and exact quotes after failed synthesis or publication" do
    broken = Class.new(Refresh::BuildTasteProfileSynthesis) do
      def call
        raise IOError, "injected processing failure"
      end
    end
    stub_const(Refresh, :BuildTasteProfileSynthesis, broken) { assert_raises(IOError) { refresh } }
    first = profile.inferences.sole
    assert_nil profile.current_revision
    added = add_profile_evidence(@viewer, notes: "Dread grew gradually.")
    failure = Class.new do
      def self.enqueue!(**)
        raise ActiveJob::EnqueueError
      end
    end
    stub_const(Ratings, :ScoreRatingQualitiesForUserJob, failure) { assert_raises(ActiveJob::EnqueueError) { refresh } }
    second = profile.inferences.find_by!(basis_inference: first)
    assert_nil profile.current_revision
    assert_equal [ added.id ], @calls.last.fetch("note_changes").pluck("after_rating_id")
    assert_equal first.result.fetch("profile"), @calls.last.dig("previous_profile", "narrative")
    claim = @calls.last.dig("previous_profile", "claims").sole
    assert_equal first.result.fetch("conclusions").sole.slice("claim", "explanation"), claim.except("supporting_notes")
    assert_equal [ [ @first.notes ], [ @second.notes ] ], claim.fetch("supporting_notes").pluck("quotes")
    assert_equal claim.fetch("supporting_notes").pluck("quotes"), claim.fetch("supporting_notes").pluck("retained_quotes")

    last = add_profile_evidence(@viewer, notes: "The silence lingered.")
    accepted = refresh
    assert_equal second, accepted.taste_profile_inference.basis_inference
    assert_equal [ last.id ], @calls.last.fetch("note_changes").pluck("after_rating_id")
    assert_equal 3, @calls.size
    assert_equal accepted, profile.revisions.sole
  end

  test "a lower minimum allows a single journal without reclassifying a previous clearing" do
    @second.rating_film.revise_rating!(previous_rating_id: @second.id, value: @second.value, notes: nil)
    cleared = refresh
    assert cleared.cleared?
    assert_empty @calls
    specialist = Refresh::TasteProfileSpecialist
    stub_const(specialist, :VERSION, "3") do
      stub_const(specialist, :MINIMUM_SUPPORTING_FILMS, 1) do
        generated = refresh
        assert_equal 1, generated.taste_profile_inference.evidence.size
        assert_equal "3", generated.taste_profile_inference.inference_policy_version
        assert_equal generated, refresh
        assert_equal 1, @calls.size
        assert cleared.reload.cleared?
        refute generated.cleared?
      end
    end
    refute profile.current_revision.cleared?
  end

  test "a cleared evidence set cannot supply old conclusions when journals return with new text" do
    original = refresh
    removed = @second.rating_film.revise_rating!(previous_rating_id: @second.id, value: @second.value, notes: nil)
    assert refresh.cleared?
    assert_equal 1, @calls.size
    @second.rating_film.revise_rating!(previous_rating_id: removed.id, value: @second.value, notes: "A different reaction.")
    current = refresh
    assert_nil current.taste_profile_inference.basis_inference
    assert_nil @calls.last.fetch("previous_profile")
    assert_equal 2, @calls.last.fetch("note_changes").size
    assert_equal original.profile, original.reload.profile
  end

  test "invalid specialist evidence cannot become the next incremental basis" do
    install_profile_transport(&profile_responder(lambda do |input:, **|
      response = answer(input:)
      response.fetch("conclusions").sole.fetch("citations").first["quote"] = "Not in the journal"
      response
    end))
    error = assert_raises(Ratings::Errors::TasteProfileRefreshFailed) { refresh }
    assert error.domain_rejection?
    assert_empty Ratings::TasteProfileInference.all
    install_profile_transport(&profile_responder(method(:answer)))
    add_profile_evidence(@viewer, notes: "More evidence.")
    assert_nil refresh.taste_profile_inference.basis_inference
    assert_nil @calls.last.fetch("previous_profile")
    assert_equal 3, @calls.last.fetch("note_changes").size
  end

  test "a new inference policy rebuilds unchanged journals once and later uses the new conclusions" do
    previous = refresh
    stub_const(Refresh::TasteProfileSpecialist, :VERSION, "3") do
      assert_equal previous, profile.current_revision
      assert_equal 1, @calls.size
      rebuilt = refresh
      assert_nil @calls.last.fetch("previous_profile")
      assert_equal [ @first.id, @second.id ], @calls.last.fetch("note_changes").pluck("after_rating_id")
      inference = rebuilt.taste_profile_inference
      assert_equal "3", inference.inference_policy_version
      assert_nil inference.basis_inference
      assert_equal rebuilt, refresh
      assert_equal 2, @calls.size

      added = add_profile_evidence(@viewer, notes: "A new journal.")
      increment = refresh
      assert_equal rebuilt.taste_profile_inference, increment.taste_profile_inference.basis_inference
      assert_equal rebuilt.profile, @calls.last.dig("previous_profile", "narrative")
      assert_equal [ added.id ], @calls.last.fetch("note_changes").pluck("after_rating_id")
      assert_equal 3, @calls.size
    end
  end

  test "an inference policy change during production blocks publication until an eligible rebuild" do
    original = refresh
    add_profile_evidence(@viewer, notes: "Another note.")
    evidence = Refresh::JournalEvidence.capture(user_id: @viewer.id)
    inference = Refresh::ObtainTasteProfileInference.new(user_id: @viewer.id, evidence:)
      .call(business_operation_id: SecureRandom.uuid, context: nil)
    candidate = Refresh::BuildTasteProfileSynthesis.new(inference:, evidence:).call
    stub_const(Refresh::TasteProfileSpecialist, :VERSION, "3") do
      assert_stale(candidate, evidence)
      assert_equal original, profile.current_revision
      rebuilt = refresh.taste_profile_inference
      assert_nil rebuilt.basis_inference
      assert_nil @calls.last.fetch("previous_profile")
      assert_equal 3, @calls.last.fetch("note_changes").size
    end
  end

  private

  def change_source(film, title:, date: nil)
    film.refresh_tmdb!(tmdb_data: { title:, release_date: date, tmdb_metadata: { "details" => {} } })
  end

  def assert_stale(synthesis, evidence)
    error = assert_raises(Ratings::Errors::TasteProfileRefreshFailed) do
      Refresh::PublishTasteProfile.call(user_id: @viewer.id, synthesis:, evidence:)
    end
    assert_equal :stale_inputs, error.reason
  end

  def profile
    Ratings::TasteProfile.find_by!(user: @viewer)
  end

  def refresh
    Refresh.call(user_id: @viewer.id)
  end

  def answer(input:, **)
    @calls << input
    text = "You enjoy quiet dread."
    { "model" => "synthetic", "profile" => text, "summary" => text,
      "conclusions" => [ { "anchor" => text, "claim" => text, "explanation" => "The journals mention pauses.",
        "citations" => profile_citations(input) } ], "usage" => { "input" => 21, "output" => 9 } }
  end
end
