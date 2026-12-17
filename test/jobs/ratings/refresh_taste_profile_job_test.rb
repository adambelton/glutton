require "test_helper"
require Rails.root.join("test/support/taste_profile_openai_stub")

class Ratings::RefreshTasteProfileJobTest < ActiveSupport::TestCase
  include TasteProfileOpenaiStub
  Job = Ratings::RefreshTasteProfileJob
  Dispatcher = Ratings::DispatchPendingProfileRefreshesJob
  ManualRefresh = Ratings::TasteProfiling::RefreshOwnTasteProfile

  setup do
    @job_adapter = Job.queue_adapter
    @dispatcher_adapter = Dispatcher.queue_adapter
    @openai_client = Rails.application.config.x.openai_client
    @existing_jobs = GoodJob::Job.ids
    Job.queue_adapter = :good_job
    Dispatcher.queue_adapter = :good_job
  end

  teardown do
    Job.queue_adapter = @job_adapter
    Dispatcher.queue_adapter = @dispatcher_adapter
    Rails.application.config.x.openai_client = @openai_client
  end

  test "queued evidence reports the next enabled check" do
    viewer = Identity::UserGuest.create!
    config = GoodJob.configuration.options
    previous = config[:enable_cron]
    config[:enable_cron] = true
    schedule.enable

    travel_to Time.utc(2026, 12, 5, 11, 5) do
      add_profile_evidence(viewer)
      feedback = Ratings::TasteProfiling::ReadRatingFeedback.call(user_id: viewer.id, since: 15.minutes.ago, rating_ids: [])
      assert_equal :queued, feedback.fetch(:summary_state)
      assert_equal Time.utc(2026, 12, 5, 11, 15), feedback.fetch(:next_summary_check)
    end
  ensure
    config[:enable_cron] = previous
  end

  test "the quarter-hour job dispatches debounced evidence and the next tick recovers provider failure" do
    tick = Time.utc(2026, 11, 9, 10)
    travel_to tick
    assert_equal [ tick + 15.minutes ], schedule.within((tick + 1.second)..(tick + 15.minutes + 1.second))
    refute schedule.enabled_by_default?

    viewer = Identity::UserGuest.create!
    rating = add_profile_evidence(viewer, notes: "Original journal evidence")
    add_profile_evidence(viewer, notes: "Other journal evidence")
    rating = rating.rating_film.revise_rating!(previous_rating_id: rating.id, value: rating.value, notes: "More recent evidence")
    rating.rating_film.revise_rating!(previous_rating_id: rating.id, value: rating.value, notes: "Latest journal evidence")
    pending = Ratings::TasteProfileRefreshRequest.find_by!(user: viewer)
    calls = []
    install_provider do |input|
      calls << input.fetch("note_changes").map { |change| change.fetch("after") }.sort
      feedback = Ratings::TasteProfiling::ReadRatingFeedback.call(user_id: viewer.id, since: tick, rating_ids: [])
      assert_equal :running, feedback.fetch(:summary_state)
      raise Timeout::Error if calls.one?

      synthesis
    end

    dispatch
    assert_empty calls
    assert_nil Ratings::TasteProfile.find_by(user: viewer)
    assert_equal :provider_failure, perform_refresh.unhandled_error.reason
    assert_equal pending.generation, pending.reload.generation
    assert_nil pending.processing_job_id

    travel 15.minutes
    dispatch
    assert_nil perform_refresh.unhandled_error
    assert_equal [ [ "Latest journal evidence", "Other journal evidence" ] ] * 2, calls
    refute Ratings::TasteProfileRefreshRequest.exists?(user: viewer)
    revision = Ratings::TasteProfile.find_by!(user: viewer).current_revision
    assert_equal revision.id, Ratings::RatingQualityReassessmentRequest.find_by!(user: viewer).taste_profile_revision_id
  end

  test "manual refresh queues immediately without manufacturing pending evidence" do
    viewer = superuser
    guest = Identity::UserGuest.create!
    assert_raises(Identity::Errors::SuperuserRequired) { ManualRefresh.enqueue!(user_id: guest.id) }
    assert_empty jobs

    install_provider { flunk "Empty evidence contacted the provider" }
    assert_no_difference "Ratings::TasteProfileRefreshRequest.count" do
      assert_equal :queued, ManualRefresh.enqueue!(user_id: viewer.id)
      assert_operator jobs.sole.scheduled_at, :<=, Time.current
      assert_equal :already_queued, ManualRefresh.enqueue!(user_id: viewer.id)
      assert_nil perform_refresh.unhandled_error
    end
  end

  test "scheduled and policy dispatch can overlap manual refresh without repeating synthesis" do
    viewer = superuser
    2.times { add_profile_evidence(viewer) }
    calls = 0
    install_provider do
      calls += 1
      if calls == 1
        dispatch
        assert_equal({ eligible: 1, enqueued: 0 }, Ratings::TasteProfiling::ReconcileProfilePolicies.enqueue!)
        assert perform_refresh(jobs.labeled("ratings-profile-refresh-system-#{viewer.id}")).retried?
      end
      synthesis
    end

    assert_equal :queued, ManualRefresh.enqueue!(user_id: viewer.id)
    assert_nil perform_refresh.unhandled_error
    travel 1.minute do
      assert_nil perform_refresh.unhandled_error
    end
    assert_empty jobs.unfinished
    assert_equal 1, calls
    assert_equal 1, Ratings::TasteProfile.find_by!(user: viewer).revisions.count
  end

  test "revoked manual authority does not consume pending evidence or block the system job" do
    viewer = superuser
    2.times { add_profile_evidence(viewer) }
    pending = Ratings::TasteProfileRefreshRequest.find_by!(user: viewer)
    assert_equal :queued, ManualRefresh.enqueue!(user_id: viewer.id)
    dispatch
    viewer.revoke_superuser!(actor: viewer)
    calls = 0
    install_provider do
      calls += 1
      synthesis
    end

    assert_nil perform_refresh(jobs.labeled("ratings-profile-refresh-manual-#{viewer.id}")).unhandled_error
    assert_equal 0, calls
    assert_equal pending.generation, pending.reload.generation
    assert_nil pending.processing_job_id
    assert_nil perform_refresh.unhandled_error
    assert_equal 1, calls
    refute Ratings::TasteProfileRefreshRequest.exists?(id: pending.id)
  end

  test "a journal change during synthesis stays pending and is published on the next pass" do
    viewer = Identity::UserGuest.create!
    rating = add_profile_evidence(viewer, notes: "Original journal evidence")
    add_profile_evidence(viewer, notes: "Another film")
    first_generation = Ratings::TasteProfileRefreshRequest.find_by!(user: viewer).generation
    notes_seen = []
    install_provider do |input|
      notes_seen << input.fetch("note_changes").map { |change| change.fetch("after") }.sort
      if notes_seen.one?
        rating.rating_film.revise_rating!(previous_rating_id: rating.id, value: rating.value, notes: "New journal evidence")
      end
      synthesis
    end

    dispatch
    assert_equal :stale_inputs, perform_refresh.unhandled_error.reason
    pending = Ratings::TasteProfileRefreshRequest.find_by!(user: viewer)
    refute_equal first_generation, pending.generation
    assert_nil pending.processing_job_id
    assert_nil Ratings::TasteProfile.find_by(user: viewer)

    travel 15.minutes
    dispatch
    assert_nil perform_refresh.unhandled_error
    assert_equal [ [ "Another film", "Original journal evidence" ], [ "Another film", "New journal evidence" ] ], notes_seen
    assert Ratings::TasteProfile.find_by!(user: viewer).current_revision
    refute Ratings::TasteProfileRefreshRequest.exists?(user: viewer)
  end

  test "a generation that restores the same evidence is acknowledged by the next job without synthesis" do
    viewer = Identity::UserGuest.create!
    rating = add_profile_evidence(viewer, notes: "Original journal evidence")
    add_profile_evidence(viewer, notes: "Another film")
    first_generation = Ratings::TasteProfileRefreshRequest.find_by!(user: viewer).generation
    calls = 0
    install_provider do
      calls += 1
      revised = rating.rating_film.revise_rating!(previous_rating_id: rating.id, value: rating.value, notes: "Temporary evidence")
      rating.rating_film.revise_rating!(previous_rating_id: revised.id, value: rating.value, notes: rating.notes)
      synthesis
    end

    dispatch
    assert_nil perform_refresh.unhandled_error
    pending = Ratings::TasteProfileRefreshRequest.find_by!(user: viewer)
    refute_equal first_generation, pending.generation

    travel 15.minutes
    dispatch
    assert_nil perform_refresh.unhandled_error
    assert_equal 1, calls
    refute Ratings::TasteProfileRefreshRequest.exists?(id: pending.id)
  end

  test "ratings without journal changes and rolled back edits do not dispatch work" do
    viewer = Identity::UserGuest.create!
    film = Registry::Film.create!(title: "Without journal evidence")
    rating_film = Ratings::RatingFilm.create!(user: viewer, film:)
    rating = rating_film.submit_rating!(value: "brilliant")
    Ratings::Rating.transaction(requires_new: true) do
      rating_film.revise_rating!(previous_rating_id: rating.id, value: rating.value, notes: "Temporary evidence")
      assert Ratings::TasteProfileRefreshRequest.exists?(user: viewer)
      raise ActiveRecord::Rollback
    end

    dispatch
    assert_empty jobs
  end

  private

  def superuser
    Identity::UserRegistered.create!(email_address: "refresh@example.test", password: "a long test password",
      password_confirmation: "a long test password", email_confirmed_at: Time.current, superuser: true)
  end

  def schedule
    GoodJob::CronEntry.find(:ratings_taste_profile_refresh)
  end

  def dispatch
    schedule.enqueue(Time.current)
    assert_nil schedule.jobs.perform_with_lock(lock_id: SecureRandom.uuid).unhandled_error
  end

  def jobs
    GoodJob::Job.job_class(Job.name).where.not(id: @existing_jobs)
  end

  def perform_refresh(scope = jobs)
    scope.perform_with_lock(lock_id: SecureRandom.uuid)
  end

  def install_provider(&answer)
    Rails.application.config.x.openai_client = taste_profile_openai_stub(->(input:, **) { answer.call(input) })
  end

  def synthesis
    { "model" => "stub", "profile" => "", "summary" => "", "conclusions" => [],
      "usage" => { "input" => 10, "output" => 2 } }
  end
end
