require "test_helper"

require Rails.root.join("test/support/taste_profile_openai_stub")

class Ratings::RefreshTasteProfilesJobTest < ActiveSupport::TestCase
  include TasteProfileOpenaiStub
  Job = Ratings::RefreshTasteProfilesJob
  RefreshOwnTasteProfile = Ratings::TasteProfiling::RefreshOwnTasteProfile

  setup do
    @adapter = Job.queue_adapter
    Job.queue_adapter = :good_job
    @openai_client = Rails.application.config.x.openai_client
  end

  teardown do
    Job.queue_adapter = @adapter
    Rails.application.config.x.openai_client = @openai_client
  end

  test "a queued summary reports the next enabled check" do
    viewer = Identity::UserGuest.create!
    config = GoodJob.configuration.options
    previous = config[:enable_cron]
    config[:enable_cron] = true
    cron = GoodJob::CronEntry.find(:ratings_taste_profile_refresh)
    cron.enable

    travel_to Time.utc(2026, 12, 5, 11, 5) do
      add_profile_evidence(viewer)
      feedback = Ratings::TasteProfiling::ReadRatingFeedback.call(user_id: viewer.id, since: 15.minutes.ago, rating_ids: [])
      assert_equal :queued, feedback.fetch(:summary_state)
      assert_equal Time.utc(2026, 12, 5, 11, 15), feedback.fetch(:next_summary_check)
    end
  ensure
    config[:enable_cron] = previous if config.present?
  end

  test "quarter-hour cron runs one batch at a time and the next tick recovers pending work" do
    cron = GoodJob::CronEntry.find(:ratings_taste_profile_refresh)
    tick = Time.utc(2026, 11, 9, 10)
    travel_to tick
    assert_equal [ tick + 15.minutes ], cron.within((tick + 1.second)..(tick + 15.minutes + 1.second))
    refute cron.enabled_by_default?

    user = Identity::UserGuest.create!
    film = Registry::Film.create!(title: "Quiet dread")
    rating_film = Ratings::RatingFilm.create!(user:, film:)
    rating_film.submit_rating!(value: "brilliant", notes: "I liked the quiet dread.")
    add_profile_evidence(user)
    calls = 0
    synthesizer = lambda do |input:, **|
      calls += 1
      assert_equal :running, Ratings::TasteProfiling::ReadRatingFeedback.call(user_id: user.id, since: tick, rating_ids: []).fetch(:summary_state)
      raise Ratings::Errors::TasteProfileRefreshFailed.new(reason: :provider_failure) if calls == 1

      { "provider" => "stub", "model" => "stub", "usage" => { "input" => 0, "output" => 0 },
        "profile" => "Enjoys quiet dread.", "summary" => "You enjoy quiet dread.",
        "conclusions" => [ { "anchor" => "Enjoys quiet dread.", "claim" => "Enjoys quiet dread.", "explanation" => "The viewer praised quiet dread.", "citations" => profile_citations(input) } ] }
    end
    Rails.application.config.x.openai_client = taste_profile_openai_stub(synthesizer)

    cron.enqueue(tick)
    assert_equal "ratings_assessment", cron.jobs.sole.queue_name
    assert_nil perform_next(cron).unhandled_error
    assert Ratings::TasteProfileRefreshRequest.exists?(user:)
    assert_equal :queued, Ratings::TasteProfiling::ReadRatingFeedback.call(user_id: user.id, since: tick, rating_ids: []).fetch(:summary_state)

    travel 15.minutes
    cron.enqueue(tick + 15.minutes)
    assert_nil perform_next(cron).unhandled_error
    assert_equal 2, calls
    refute Ratings::TasteProfileRefreshRequest.exists?(user:)
    assert_equal :refreshed, Ratings::TasteProfiling::ReadRatingFeedback.call(user_id: user.id, since: tick, rating_ids: []).fetch(:summary_state)
    revision = Ratings::TasteProfile.find_by!(user:).current_revision
    assert_equal "Enjoys quiet dread.", revision.profile
    assert_equal revision.id, Ratings::RatingQualityReassessmentRequest.find_by!(user:).taste_profile_revision_id
  end

  test "manual refresh is scoped to one superuser and coalesces duplicate requests" do
    user = Identity::UserRegistered.create!(email_address: "refresh@example.test", password: "a long test password",
      password_confirmation: "a long test password", email_confirmed_at: Time.current, superuser: true)
    other = Identity::UserGuest.create!
    film = Registry::Film.create!(title: "Quiet dread")
    [ user, other ].each do |viewer|
      Ratings::RatingFilm.create!(user: viewer, film:).submit_rating!(value: "brilliant", notes: "Reflection #{viewer.id}")
      add_profile_evidence(viewer)
    end
    cron = GoodJob::CronEntry.find(:ratings_taste_profile_refresh)
    requests = []
    synthesizer = lambda do |input:, **|
      notes = input.fetch("note_changes").select { |change| change.fetch("after_rating_id") }
      notes = notes.first
      requests << notes.fetch("after")
      cron.enqueue(Time.current)
      assert perform_next(cron).retried?

      { "provider" => "stub", "model" => "stub", "usage" => { "input" => 0, "output" => 0 },
        "profile" => "Enjoys dread.", "summary" => "You enjoy dread.",
        "conclusions" => [ { "anchor" => "Enjoys dread.", "claim" => "Enjoys dread.", "explanation" => "Source notes.",
          "citations" => profile_citations(input) } ] }
    end
    Rails.application.config.x.openai_client = taste_profile_openai_stub(synthesizer)

    assert_equal :queued, RefreshOwnTasteProfile.enqueue!(user_id: user.id)
    assert_equal :already_queued, RefreshOwnTasteProfile.enqueue!(user_id: user.id)
    assert_raises(Identity::Errors::SuperuserRequired) { RefreshOwnTasteProfile.enqueue!(user_id: other.id) }
    assert_empty requests
    jobs = GoodJob::Job.where(job_class: Job.name, cron_key: nil)
    assert_nil jobs.perform_with_lock(lock_id: SecureRandom.uuid, lock_strategy: :skiplocked).unhandled_error

    assert_equal [ "Reflection #{user.id}" ], requests
    assert Ratings::TasteProfile.exists?(user:)
    refute Ratings::TasteProfile.exists?(user: other)
    assert Ratings::TasteProfileRefreshRequest.exists?(user: other)
  end

  test "an individual job rechecks authorisation before consuming pending work" do
    user = Identity::UserRegistered.create!(email_address: "revoked-refresh@example.test", password: "a long test password",
      password_confirmation: "a long test password", email_confirmed_at: Time.current, superuser: true)
    2.times { add_profile_evidence(user) }
    pending = Ratings::TasteProfileRefreshRequest.find_by!(user:)
    Rails.application.config.x.openai_client = taste_profile_openai_stub(->(**) { flunk "Revoked refresh contacted the provider" })

    assert_equal :queued, RefreshOwnTasteProfile.enqueue!(user_id: user.id)
    user.revoke_superuser!(actor: user)
    assert_nil profile_jobs.perform_with_lock(lock_id: SecureRandom.uuid, lock_strategy: :skiplocked).unhandled_error

    unchanged = Ratings::TasteProfileRefreshRequest.find_by!(user:)
    assert_equal pending.generation, unchanged.generation
    assert_nil unchanged.processing_job_id
    refute Ratings::TasteProfile.exists?(user:)
  end

  test "the bulk worker can recover a failed individual refresh" do
    user = Identity::UserRegistered.create!(email_address: "retry-refresh@example.test", password: "a long test password",
      password_confirmation: "a long test password", email_confirmed_at: Time.current, superuser: true)
    2.times { add_profile_evidence(user) }
    pending = Ratings::TasteProfileRefreshRequest.find_by!(user:)
    attempts = 0
    Rails.application.config.x.openai_client = taste_profile_openai_stub(lambda do |**|
      attempts += 1
      raise Ratings::Errors::TasteProfileRefreshFailed.new(reason: :provider_failure) if attempts == 1

      { "model" => "stub", "profile" => "", "summary" => "", "conclusions" => [],
        "usage" => { "input" => 10, "output" => 2 } }
    end)

    assert_equal :queued, RefreshOwnTasteProfile.enqueue!(user_id: user.id)
    assert_nil profile_jobs.perform_with_lock(lock_id: SecureRandom.uuid, lock_strategy: :skiplocked).unhandled_error
    assert_equal pending.generation, Ratings::TasteProfileRefreshRequest.find_by!(user:).generation
    assert_nil pending.reload.processing_job_id
    refute Ratings::TasteProfile.exists?(user:)

    assert_equal :queued, Job.enqueue_sweep!
    assert_nil profile_jobs.perform_with_lock(lock_id: SecureRandom.uuid, lock_strategy: :skiplocked).unhandled_error
    assert_equal 2, attempts
    assert Ratings::TasteProfile.find_by!(user:).current_revision
    refute Ratings::TasteProfileRefreshRequest.exists?(user:)
  end

  test "an operator can queue an immediate sweep while a scheduled sweep and a delayed retry exist" do
    viewer = Identity::UserGuest.create!
    2.times { add_profile_evidence(viewer) }
    calls = 0
    Rails.application.config.x.openai_client = taste_profile_openai_stub(lambda do |**|
      calls += 1
      assert_equal :queued, Job.enqueue_sweep!
      assert profile_jobs.perform_with_lock(lock_id: SecureRandom.uuid, lock_strategy: :skiplocked).retried?
      assert_equal :queued, Job.enqueue_sweep!
      assert_equal :already_queued, Job.enqueue_sweep!
      { "model" => "stub", "profile" => "", "summary" => "", "conclusions" => [],
        "usage" => { "input" => 10, "output" => 2 } }
    end)

    cron = GoodJob::CronEntry.find(:ratings_taste_profile_refresh)
    cron.enqueue(Time.current)
    assert_equal :already_queued, Job.enqueue_sweep!
    assert_nil perform_next(cron).unhandled_error
    assert_nil profile_jobs.perform_with_lock(lock_id: SecureRandom.uuid, lock_strategy: :skiplocked).unhandled_error
    travel 1.minute do
      assert_nil profile_jobs.perform_with_lock(lock_id: SecureRandom.uuid, lock_strategy: :skiplocked).unhandled_error
    end
    assert_equal 1, calls
    assert_empty profile_jobs.unfinished
    refute Ratings::TasteProfileRefreshRequest.exists?(user: viewer)
  end

  test "an operator sweep starts before a future scheduled bulk job" do
    viewer = Identity::UserGuest.create!
    2.times { add_profile_evidence(viewer) }
    calls = 0
    Rails.application.config.x.openai_client = taste_profile_openai_stub(lambda do |**|
      calls += 1
      { "model" => "stub", "profile" => "", "summary" => "", "conclusions" => [],
        "usage" => { "input" => 10, "output" => 2 } }
    end)
    Job.set(wait: 15.minutes).perform_later

    assert_equal :queued, Job.enqueue_sweep!
    assert_nil profile_jobs.perform_with_lock(lock_id: SecureRandom.uuid, lock_strategy: :skiplocked).unhandled_error
    assert Ratings::TasteProfile.find_by!(user: viewer).current_revision
    assert_equal 1, calls
    refute Ratings::TasteProfileRefreshRequest.exists?(user: viewer)

    travel 16.minutes do
      assert_nil profile_jobs.perform_with_lock(lock_id: SecureRandom.uuid, lock_strategy: :skiplocked).unhandled_error
    end
    assert_equal 1, calls
  end

  test "a sweep leaves evidence that changed during synthesis pending for the next sweep" do
    viewer = Identity::UserGuest.create!
    rating = add_profile_evidence(viewer, notes: "Original journal evidence")
    add_profile_evidence(viewer, notes: "Another film")
    notes_seen = []
    Rails.application.config.x.openai_client = taste_profile_openai_stub(lambda do |input:, **|
      notes_seen << input.fetch("note_changes").map { |change| change.fetch("after") }
      if notes_seen.one?
        rating.rating_film.revise_rating!(previous_rating_id: rating.id, value: rating.value, notes: "New journal evidence")
      end
      { "model" => "stub", "profile" => "", "summary" => "", "conclusions" => [],
        "usage" => { "input" => 10, "output" => 2 } }
    end)

    assert_equal :queued, Job.enqueue_sweep!
    assert_nil profile_jobs.perform_with_lock(lock_id: SecureRandom.uuid, lock_strategy: :skiplocked).unhandled_error
    assert Ratings::TasteProfileRefreshRequest.exists?(user: viewer)
    assert_nil Ratings::TasteProfile.find_by(user: viewer)&.current_revision

    cron = GoodJob::CronEntry.find(:ratings_taste_profile_refresh)
    cron.enqueue(Time.current)
    assert_nil perform_next(cron).unhandled_error
    assert_equal [ [ "Another film", "Original journal evidence" ], [ "Another film", "New journal evidence" ] ], notes_seen.map(&:sort)
    assert Ratings::TasteProfile.find_by!(user: viewer).current_revision
    refute Ratings::TasteProfileRefreshRequest.exists?(user: viewer)
  end

  private

  def perform_next(cron)
    cron.jobs.perform_with_lock(lock_id: SecureRandom.uuid, lock_strategy: :skiplocked)
  end

  def profile_jobs
    GoodJob::Job.job_class(Job.name).where(cron_key: nil)
  end
end
