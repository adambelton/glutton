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
    assert_nil observed.taste_profile_synthesis
    assert_empty parent.inferences
    assert_empty parent.syntheses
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
    candidate = parent.syntheses.sole
    first = refresh
    assert_equal candidate, first.taste_profile_synthesis
    assert_nil @calls.sole.fetch("previous_profile")
    assert_equal [ @first.id, @second.id ], @calls.sole.fetch("note_changes").pluck("after_rating_id")
    assert_nil first.taste_profile_synthesis.taste_profile_inference.basis_revision_id
    assert_equal first, Request.sole.taste_profile_revision
    assert_equal observed, parent.revisions.order(:id).first
    @first.rating_film.revise_rating!(previous_rating_id: @first.id, value: "pretty_good", notes: @first.notes)
    assert_no_enqueued_jobs only: Scoring do
      assert_equal first, refresh
      assert_equal first, Refresh.call(user_id: @viewer.id, explicit: true)
    end
    assert_equal [ 1, 1, 1, 2 ], [ @calls.size, parent.inferences.count, parent.syntheses.count, parent.revisions.count ]
    assert_equal @first.notes, observed.reload.evidence.first.fetch("text")
    add_profile_evidence(@viewer, notes: "A slow build worked.")
    next_revision = refresh
    assert_equal 2, @calls.size
    assert_equal first.profile, @calls.last.dig("previous_profile", "narrative")
    assert_equal 1, @calls.last.fetch("note_changes").size
    assert_equal first, next_revision.taste_profile_synthesis.taste_profile_inference.basis_revision
  end

  test "only a summary transformed by interpretation needs a stored override" do
    first = refresh
    assert_nil first.taste_profile_synthesis.normalized_summary
    assert_nil first.taste_profile_synthesis.citation_evidence
    assert_equal first.summary, first.taste_profile_synthesis.taste_profile_inference.result.fetch("summary")
    add_profile_evidence(@viewer)
    install_profile_transport(&profile_responder(lambda do |input:, **|
      answer(input:).merge("summary" => "  Edited preview.  ")
    end))
    changed = refresh
    assert_equal "Edited preview.", changed.summary
    assert_equal changed.summary, changed.taste_profile_synthesis.normalized_summary
    assert_equal "  Edited preview.  ", changed.taste_profile_synthesis.taste_profile_inference.result.fetch("summary")
  end

  test "an explicitly admitted identical submission keeps originating references and independent rating scoring" do
    original = refresh
    old_citations = original.annotations.sole.fetch("citations")
    pending = Request.sole
    replacement = Ratings::RatingRecording::ReviseRating.call(user_id: @viewer.id, rating_film_id: @first.rating_film_id,
      previous_rating_id: @first.id, value: "pretty_good", notes: @first.notes)
    assert_enqueued_with(job: Ratings::ScoreRatingQualitiesJob, args: [ replacement.id ])
    assert_no_enqueued_jobs only: Scoring do
      assert_equal original, refresh
      assert_equal original, Refresh.call(user_id: @viewer.id, explicit: true)
    end
    assert_equal [ 1, 1, 1, 1 ], [ @calls.size, profile.inferences.count, profile.syntheses.count, profile.revisions.count ]
    assert_equal old_citations, profile.current_revision.annotations.sole.fetch("citations")
    assert_includes old_citations.pluck("rating_id"), @first.id
    assert_equal pending, Request.sole
  end

  test "processing-only reconciliation reuses an incremental inference and remaps its citations" do
    basis = refresh
    add_profile_evidence(@viewer, notes: "The long takes were eerie.")
    current = refresh
    inference = current.taste_profile_synthesis.taste_profile_inference
    assert_equal basis, inference.basis_revision
    assert_equal 1, @calls.last.fetch("note_changes").size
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
      assert_equal inference, replacement_revision.taste_profile_synthesis.taste_profile_inference
      assert_equal "2", replacement_revision.taste_profile_synthesis.processing_policy_version
      replacement_revision.taste_profile_synthesis.citation_evidence.each do |reference|
        assert_empty reference.keys - %w[rating_id film_id film_release_date]
      end
      assert_includes replacement_revision.annotations.sole.fetch("citations").pluck("rating_id"), replacement.id
      assert_includes current.annotations.sole.fetch("citations").pluck("rating_id"), @first.id
      assert_equal 3, profile.revisions.count
      assert_equal 0, reconcile.enqueue!(scope: "processing").fetch(:eligible)
      assert_stale(current.taste_profile_synthesis)
    end
  end

  test "changed context invalidates a running publication while ordinary admission ignores context alone" do
    film = @first.rating_film.film
    original = refresh
    change_source(film, title: "Changed title")
    assert_equal original, refresh
    assert_equal 1, @calls.size

    add_profile_evidence(@viewer, notes: "The soundtrack faded away.")
    install_profile_transport(&profile_responder(lambda do |input:, **|
      change_source(film, title: "Newer title")
      answer(input:)
    end))
    error = assert_raises(Ratings::Errors::TasteProfileRefreshFailed) { refresh }
    assert_equal :stale_inputs, error.reason
    assert_equal original, profile.current_revision
    assert_equal 2, profile.inferences.count
    assert_equal 2, profile.syntheses.count
  end

  test "release date changes do not invalidate a running result" do
    film = @first.rating_film.film
    install_profile_transport(&profile_responder(lambda do |input:, **|
      change_source(film, title: film.title, date: Date.new(1980, 1, 1))
      answer(input:)
    end))
    original = refresh
    assert_equal original, Refresh.call(user_id: @viewer.id, explicit: true)
    assert_equal 1, @calls.size
  end

  test "a live candidate advances past an intervening head and old evidence cannot regress it" do
    original = refresh
    add_profile_evidence(@viewer, notes: "Another note.")
    evidence = Refresh::JournalEvidence.capture(user_id: @viewer.id)
    inference = Refresh::ObtainTasteProfileInference.new(user_id: @viewer.id, evidence:, revision: original)
      .call(business_operation_id: SecureRandom.uuid, context: nil)
    candidate = Refresh::BuildTasteProfileSynthesis.new(user_id: @viewer.id, inference:, evidence:).call
    intervening = stub_const(Refresh::BuildTasteProfileSynthesis, :VERSION, "old") { refresh }
    refute_equal original, intervening
    assert_enqueued_jobs 1, only: Scoring do
      latest = Refresh::PublishTasteProfile.call(user_id: @viewer.id, synthesis: candidate)
      assert_equal candidate, latest.taste_profile_synthesis
      assert_equal latest, Refresh::PublishTasteProfile.call(user_id: @viewer.id, synthesis: candidate)
      assert_stale(original.taste_profile_synthesis)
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
    candidate = profile.syntheses.where.missing(:revision).sole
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
      assert_equal candidate, refresh.taste_profile_synthesis
    end
    assert_equal 2, @calls.size
    assert_equal 2, profile.syntheses.count
  end

  test "same-profile storage links and publication reject a different viewer" do
    other = Identity::UserGuest.create!
    other_profile = Ratings::TasteProfile.create!(user: other)
    current = refresh
    synthesis = current.taste_profile_synthesis
    inference = synthesis.taste_profile_inference
    assert_raises(Ratings::Errors::TasteProfileRefreshFailed) do
      Refresh::PublishTasteProfile.call(user_id: other.id, synthesis:)
    end

    # Storage contract only. Both composite keys reject otherwise valid foreign IDs.
    assert_raises(ActiveRecord::InvalidForeignKey) do
      Ratings::TasteProfile.transaction(requires_new: true) do
        other_profile.syntheses.create!(taste_profile_inference: inference, processing_policy_version: "1",
          annotations: [])
      end
    end
    assert_raises(ActiveRecord::InvalidForeignKey) do
      Ratings::TasteProfile.transaction(requires_new: true) do
        other_profile.inferences.create!(basis_revision: current, inference_policy_version: "2",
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
    assert_equal first.taste_profile_synthesis.taste_profile_inference, third.taste_profile_synthesis.taste_profile_inference
    refute_equal first.taste_profile_synthesis, third.taste_profile_synthesis
    assert_equal [ first.id, second.id, third.id ], profile.revisions.order(:id).ids
    assert_includes third.annotations.sole.fetch("citations").pluck("rating_id"), restored.id
    assert_includes first.annotations.sole.fetch("citations").pluck("rating_id"), @first.id
  end

  test "a competing synthesis with different conclusions cannot displace equivalent accepted coverage" do
    current = refresh
    inference = current.taste_profile_synthesis.taste_profile_inference
    other = profile.inferences.create!(evidence: inference.evidence, model: inference.model,
      inference_policy_version: inference.inference_policy_version, provenance: inference.provenance.merge("business_operation_id" => SecureRandom.uuid),
      result: inference.result.merge("summary" => "Another valid summary."))
    evidence = Refresh::JournalEvidence.capture(user_id: @viewer.id)
    conflicting = Refresh::BuildTasteProfileSynthesis.new(user_id: @viewer.id, inference: other, evidence:).call
    assert_no_enqueued_jobs only: Scoring do
      assert_stale(conflicting)
      assert_equal current, Refresh.call(user_id: @viewer.id, explicit: true)
    end
    assert_equal current, profile.revisions.sole
    assert_equal 1, @calls.size
  end

  test "a new inference policy rebuilds unchanged journals once and later uses the new conclusions" do
    previous = refresh
    stub_const(Refresh::TasteProfileSpecialist, :VERSION, "3") do
      assert_equal previous, profile.current_revision
      assert_equal 1, @calls.size
      rebuilt = Refresh.call(user_id: @viewer.id, explicit: true)
      assert_nil @calls.last.fetch("previous_profile")
      assert_equal [ @first.id, @second.id ], @calls.last.fetch("note_changes").pluck("after_rating_id")
      inference = rebuilt.taste_profile_synthesis.taste_profile_inference
      assert_equal "3", inference.inference_policy_version
      assert_nil inference.basis_revision
      assert_equal rebuilt, refresh
      assert_equal 2, @calls.size

      added = add_profile_evidence(@viewer, notes: "A new journal.")
      increment = refresh
      assert_equal rebuilt, increment.taste_profile_synthesis.taste_profile_inference.basis_revision
      assert_equal rebuilt.profile, @calls.last.dig("previous_profile", "narrative")
      assert_equal [ added.id ], @calls.last.fetch("note_changes").pluck("after_rating_id")
      assert_equal 3, @calls.size
    end
  end

  test "an inference policy change during production blocks publication until an eligible rebuild" do
    original = refresh
    add_profile_evidence(@viewer, notes: "Another note.")
    evidence = Refresh::JournalEvidence.capture(user_id: @viewer.id)
    inference = Refresh::ObtainTasteProfileInference.new(user_id: @viewer.id, evidence:, revision: original)
      .call(business_operation_id: SecureRandom.uuid, context: nil)
    candidate = Refresh::BuildTasteProfileSynthesis.new(user_id: @viewer.id, inference:, evidence:).call
    stub_const(Refresh::TasteProfileSpecialist, :VERSION, "3") do
      assert_stale(candidate)
      assert_equal original, profile.current_revision
      rebuilt = refresh.taste_profile_synthesis.taste_profile_inference
      assert_nil rebuilt.basis_revision
      assert_nil @calls.last.fetch("previous_profile")
      assert_equal 3, @calls.last.fetch("note_changes").size
    end
  end

  private

  def change_source(film, title:, date: nil)
    film.refresh_tmdb!(tmdb_data: { title:, release_date: date, tmdb_metadata: { "details" => {} } })
  end

  def assert_stale(synthesis)
    error = assert_raises(Ratings::Errors::TasteProfileRefreshFailed) do
      Refresh::PublishTasteProfile.call(user_id: @viewer.id, synthesis:)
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
