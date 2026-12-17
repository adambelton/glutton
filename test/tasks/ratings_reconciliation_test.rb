require "test_helper"
require "rake"
require "timeout"
require Rails.root.join("test/support/taste_profile_openai_stub")

class RatingsReconciliationTest < ActiveSupport::TestCase
  include TasteProfileOpenaiStub
  self.use_transactional_tests = false

  RATING_JOB = Ratings::AssessRatingQualitiesJob
  PROFILE_JOB = Ratings::RefreshTasteProfilesJob
  RATING_TASK = "ratings:reconcile_quality_assessment_policies"
  PROFILE_TASK = "ratings:reconcile_glutton_profile_policies"

  setup do
    @adapter = RATING_JOB.queue_adapter
    @profile_adapter = PROFILE_JOB.queue_adapter
    RATING_JOB.queue_adapter = :good_job
    PROFILE_JOB.queue_adapter = :good_job
    @user = Identity::UserGuest.create!
    @other_viewers = []
    @openai_client = Rails.application.config.x.openai_client
    @quality = quality_categories(:tone).qualities.create!(name: "Reconciliation fixture")
    @film_ids = []
    @existing_jobs = GoodJob::Job.ids
    @threads = []
    @rake_application = Rake.application
    Rake.application = Rake::Application.new
    Rails.application.load_tasks
  end

  teardown do
    @threads.each { |thread| thread.kill.join if thread.alive? }
    GoodJob::Job.where.not(id: @existing_jobs).delete_all
    @user.destroy_with_activity!
    @other_viewers.each(&:destroy_with_activity!)
    Registry::FilmQuality.where(film_id: @film_ids).delete_all
    Registry::Film.where(id: @film_ids).delete_all
    @quality.destroy!
    RATING_JOB.queue_adapter = @adapter
    PROFILE_JOB.queue_adapter = @profile_adapter
    Rails.application.config.x.openai_client = @openai_client
    Rake.application = @rake_application
  end

  test "commands independently queue eligible work and safely repeat" do
    rating = rating_under_previous_policy("Film to reconcile")
    publish_profile_under_previous_policy
    previous = rating.rating_quality_assessments.sole

    assert_no_difference "Ratings::TasteProfileRefreshRequest.count" do
      assert_equal "eligible=1 enqueued=1\n", invoke(RATING_TASK)
      assert_equal "eligible=1 enqueued=0\n", invoke(RATING_TASK)
    end
    assert_equal previous, rating.rating_quality_assessments.sole
    assert_equal [ rating.id ], rating_jobs.sole.serialized_params.fetch("arguments")

    assert_no_difference -> { rating_jobs.count } do
      assert_equal "eligible=1 requested=1 sweep=queued\n", invoke(PROFILE_TASK)
      pending = Ratings::TasteProfileRefreshRequest.find_by!(user: @user)
      assert_equal "eligible=1 requested=0 sweep=already_queued\n", invoke(PROFILE_TASK)
      assert_equal pending.generation, pending.reload.generation
      sweep = profile_jobs.sole
      assert_nil sweep.cron_key
      assert_empty sweep.serialized_params.fetch("arguments")
      assert_operator sweep.scheduled_at, :<=, Time.current
    end
  end

  test "concurrent operators preserve one profile request and produce one replacement" do
    rating = rating_under_previous_policy("Concurrent film")
    publish_profile_under_previous_policy

    ratings = concurrently { Ratings::QualityScoring::EnqueueRatingQualityReassessments.enqueue! }
    assert_equal [ 1, 1 ], ratings.pluck(:eligible)
    assert_equal [ 0, 1 ], ratings.pluck(:enqueued).sort
    assert_equal [ rating.id ], rating_jobs.sole.serialized_params.fetch("arguments")

    profiles = concurrently { Ratings::TasteProfiling::RequestPolicyRefreshes.enqueue! }
    assert_equal [ 1, 1 ], profiles.pluck(:eligible)
    assert_equal [ 0, 1 ], profiles.pluck(:requested).sort
    assert_equal @user, Ratings::TasteProfileRefreshRequest.where(user: @user).sole.user

    calls = use_profile_provider
    queued = profile_jobs.unfinished.count
    assert_includes 1..2, queued
    queued.times do
      assert_nil profile_jobs.perform_with_lock(lock_id: SecureRandom.uuid, lock_strategy: :skiplocked).unhandled_error
    end
    assert_equal 1, calls.size
    assert_equal 2, Ratings::TasteProfile.find_by!(user: @user).revisions.count
    refute Ratings::TasteProfileRefreshRequest.exists?(user: @user)
  end

  test "pending first profile evidence starts an immediate sweep on its own" do
    add_evidence(@user, notes: "The gradual build worked.")
    add_evidence(@user, notes: "The shadows held my attention.")
    request = Ratings::TasteProfileRefreshRequest.find_by!(user: @user)
    assert_nil Ratings::TasteProfile.find_by(user: @user)

    calls = use_profile_provider
    assert_equal "eligible=0 requested=0 sweep=queued\n", invoke(PROFILE_TASK)
    assert_equal "eligible=0 requested=0 sweep=already_queued\n", invoke(PROFILE_TASK)
    assert_empty calls
    assert_equal request.generation, request.reload.generation

    perform_profile_sweep(cron_key: nil)
    assert_equal 1, calls.size
    assert Ratings::TasteProfile.find_by!(user: @user).current_revision
    refute Ratings::TasteProfileRefreshRequest.exists?(user: @user)
  end

  test "retry queues surviving refresh requests after an immediate sweep enqueue failure" do
    requests = fail_immediate_sweep
    calls = use_profile_provider

    assert_no_difference "Ratings::TasteProfileRefreshRequest.count" do
      assert_equal "eligible=2 requested=0 sweep=queued\n", invoke(PROFILE_TASK)
      assert_equal "eligible=2 requested=0 sweep=already_queued\n", invoke(PROFILE_TASK)
    end
    requests.each { |request| assert_equal request.generation, request.class.find(request.id).generation }
    perform_profile_sweep(cron_key: nil)
    assert_equal 2, calls.size
    assert_empty Ratings::TasteProfileRefreshRequest.where(id: requests.map(&:id))
  end

  test "the scheduled sweep independently recovers a failed immediate enqueue" do
    requests = fail_immediate_sweep
    calls = use_profile_provider

    cron = GoodJob::CronEntry.find(:ratings_taste_profile_refresh)
    cron.enqueue(Time.current)
    perform_profile_sweep(cron_key: cron.key)
    assert_equal 2, calls.size
    assert_empty Ratings::TasteProfileRefreshRequest.where(id: requests.map(&:id))
  end

  test "overlapping scoring entry points reuse the first accepted result" do
    rating = rating_under_previous_policy("Concurrent scoring")
    provider_started, release_provider, second_pid = Queue.new, Queue.new, Queue.new
    requests = Queue.new
    client = Object.new
    client.define_singleton_method(:configuration) { { "model" => "jev-1.14.0" } }
    client.define_singleton_method(:answer) do |questions:, **|
      raise "Rating judgment held a database transaction" if Ratings::Rating.current_transaction.open?

      requests << true
      provider_started << true
      release_provider.pop
      { "model" => "jev-1.14.0", "usage" => { "input_tokens" => 10, "output_tokens" => 2 },
        "answers" => questions.keys.index_with { { "type" => "noul", "noul" => 0.1 } } }
    end
    score = -> { Ratings::QualityScoring::ScoreRatingQualities.call(rating_id: rating.id, client:, tracer_provider: nil) }
    @threads << Thread.new(&score)
    Timeout.timeout(5) { provider_started.pop }

    @threads << Thread.new do
      ActiveRecord::Base.connection_pool.with_connection do |connection|
        second_pid << connection.select_value("SELECT pg_backend_pid()")
        score.call
      end
    end
    pid = Timeout.timeout(5) { second_pid.pop }
    Timeout.timeout(5) do
      query = "SELECT EXISTS (SELECT 1 FROM pg_locks WHERE pid = #{Integer(pid)} AND locktype = 'advisory' AND NOT granted)"
      sleep 0.01 until ActiveRecord::Base.connection.select_value(query)
    end
    release_provider << true

    accepted, duplicate = Timeout.timeout(5) { @threads.map(&:value) }
    assert_equal accepted, rating.rating_quality_assessments.order(:id).last
    assert_nil duplicate
    assert_equal 2, rating.rating_quality_assessments.count
    assert_equal 1, requests.size
  end

  test "scoring can recover on another database session after provider failure and interruption" do
    rating = rating_under_previous_policy("Interrupted scoring")
    previous = rating.rating_quality_assessments.sole
    client = Object.new
    client.define_singleton_method(:configuration) { { "model" => "jev-1.14.0" } }
    score = -> { Ratings::QualityScoring::ScoreRatingQualities.call(rating_id: rating.id, client:, tracer_provider: nil) }
    provider_started = Queue.new
    keep_provider_waiting = Queue.new
    client.define_singleton_method(:answer) { |**| raise TypeSafeClient::Error.new(reason: :timeout) }
    assert_raises(Ratings::Errors::QualityAssessmentFailed) { score.call }
    assert_equal previous, rating.rating_quality_assessments.sole

    Ratings::Rating.with_connection do |connection|
      client.define_singleton_method(:answer) do |**|
        provider_started << Ratings::Rating.with_connection { |worker_connection| worker_connection.select_value("SELECT pg_backend_pid()") }
        keep_provider_waiting.pop
      end
      interrupted = Thread.new(&score)
      @threads << interrupted
      interrupted_pid = Timeout.timeout(5) { provider_started.pop }
      refute_equal interrupted_pid, connection.select_value("SELECT pg_backend_pid()")
      Timeout.timeout(5) { interrupted.kill.join }
      assert_equal previous, rating.rating_quality_assessments.sole

      client.define_singleton_method(:answer) do |questions:, **|
        { "model" => "jev-1.14.0", "usage" => { "input_tokens" => 10, "output_tokens" => 2 },
          "answers" => questions.keys.index_with { { "type" => "noul", "noul" => 0.1 } } }
      end
      recovered = Timeout.timeout(5, Timeout::Error) { score.call }
      assert_equal recovered, rating.rating_quality_assessments.order(:id).last
      assert_equal 2, rating.rating_quality_assessments.count
    end
  end

  test "an interrupted enqueue rolls back the pending job and the command can be retried" do
    rating = rating_under_previous_policy("Interrupted work")
    previous = rating.rating_quality_assessments.sole
    adapter = RATING_JOB.queue_adapter.dup
    enqueue = adapter.method(:enqueue)
    adapter.define_singleton_method(:enqueue) do |job|
      enqueue.call(job)
      raise ActiveJob::EnqueueError, "private queue failure"
    end
    RATING_JOB.queue_adapter = adapter

    assert_no_difference -> { rating_jobs.count } do
      assert_raises(ActiveJob::EnqueueError) { Ratings::QualityScoring::EnqueueRatingQualityReassessments.enqueue! }
    end
    assert_equal previous, rating.rating_quality_assessments.sole

    RATING_JOB.queue_adapter = :good_job
    assert_equal "eligible=1 enqueued=1\n", invoke(RATING_TASK)
  end

  test "stale policies do not admit work for an expired viewer" do
    rating_under_previous_policy("Expired viewer")
    publish_profile_under_previous_policy
    add_evidence(@user, notes: "Pending evidence for a viewer who expires.")

    travel Identity::UserGuest::EXPIRY_DURATION + 1.hour do
      assert_equal "eligible=0 enqueued=0\n", invoke(RATING_TASK)
      assert_equal "eligible=0 requested=0 sweep=not_needed\n", invoke(PROFILE_TASK)
    end
    assert_empty rating_jobs
    assert Ratings::TasteProfileRefreshRequest.exists?(user: @user)
  end

  test "compatible policies require no work and the release entry point is absent" do
    assert_equal "eligible=0 enqueued=0\n", invoke(RATING_TASK)
    assert_equal "eligible=0 requested=0 sweep=not_needed\n", invoke(PROFILE_TASK)
    assert_empty profile_jobs
    refute Rake::Task.task_defined?("release:enqueue_post_deploy")
    refute ActiveRecord::Base.connection.data_source_exists?(:post_deploy_runs)
  end

  private

  def invoke(name)
    stdout, = capture_io { invoke_task(name) }
    stdout
  end

  def invoke_task(name)
    task = Rake::Task[name]
    task.reenable
    task.invoke
  end

  def rating_jobs
    GoodJob::Job.where(job_class: RATING_JOB.name).where.not(id: @existing_jobs)
  end

  def profile_jobs
    GoodJob::Job.where(job_class: PROFILE_JOB.name).where.not(id: @existing_jobs)
  end

  def perform_profile_sweep(cron_key:)
    jobs = profile_jobs.unfinished.where(cron_key:)
    assert_equal 1, jobs.count
    assert_nil jobs.perform_with_lock(lock_id: SecureRandom.uuid, lock_strategy: :skiplocked).unhandled_error
  end

  def use_profile_provider
    calls = []
    Rails.application.config.x.openai_client = taste_profile_openai_stub(lambda do |input:, **|
      calls << input.fetch("note_changes").size
      { "model" => "stub", "profile" => "", "summary" => "", "conclusions" => [],
        "usage" => { "input" => 10, "output" => 2 } }
    end)
    calls
  end

  def fail_immediate_sweep
    second_viewer = Identity::UserGuest.create!
    @other_viewers << second_viewer
    [ @user, second_viewer ].each { |viewer| publish_profile_under_previous_policy(viewer) }
    accepted_revisions = [ @user, second_viewer ].map { |viewer| Ratings::TasteProfile.find_by!(user: viewer).current_revision }
    add_evidence(second_viewer, notes: "A pending journal change.")
    pending = Ratings::TasteProfileRefreshRequest.find_by!(user: second_viewer)
    processing_job_id = SecureRandom.uuid
    pending.begin_processing!(job_id: processing_job_id)
    Rails.application.config.x.openai_client = taste_profile_openai_stub(->(**) { flunk "The command must only enqueue" })

    adapter = PROFILE_JOB.queue_adapter.dup
    adapter.define_singleton_method(:enqueue) { |_| raise ActiveJob::EnqueueError, "private queue failure" }
    PROFILE_JOB.queue_adapter = adapter

    stdout, stderr = capture_io do
      error = assert_raises(SystemExit) { invoke_task(PROFILE_TASK) }
      assert_equal 1, error.status
    end
    assert_empty stdout
    assert_includes stderr, "Glutton Profile reconciliation failed (ActiveJob::EnqueueError)"
    refute_includes stderr, "private queue failure"
    assert_empty profile_jobs
    fresh_request = Ratings::TasteProfileRefreshRequest.find_by!(user: @user)
    assert_equal [ pending.generation, processing_job_id, pending.generation ],
      pending.reload.values_at(:generation, :processing_job_id, :processing_generation)
    accepted_revisions.each { |revision| assert_equal revision, revision.taste_profile.current_revision }
    [ fresh_request, pending ]
  ensure
    PROFILE_JOB.queue_adapter = :good_job
  end

  def concurrently(&operation)
    ready = Queue.new
    start = Queue.new
    workers = 2.times.map do
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do |connection|
          ready << connection.select_value("SELECT pg_backend_pid()")
          start.pop
          operation.call
        end
      end
    end
    @threads.concat(workers)
    pids = Timeout.timeout(5) { 2.times.map { ready.pop } }
    assert_equal 2, pids.uniq.size
    2.times { start << true }
    Timeout.timeout(10) { workers.map(&:value) }
  end


  def add_evidence(viewer, notes:)
    @film_ids << add_profile_evidence(viewer, notes:).rating_film.film_id
  end

  def publish_profile_under_previous_policy(viewer = @user)
    add_evidence(viewer, notes: "The gradual build worked.")
    add_evidence(viewer, notes: "The shadows held my attention.")
    client = taste_profile_openai_stub(lambda do |**|
      { "model" => "stub", "profile" => "", "summary" => "", "conclusions" => [],
        "usage" => { "input" => 10, "output" => 2 } }
    end)
    stub_const(Ratings::TasteProfiling::GenerateTasteProfile, :INSTRUCTIONS, "Previous synthesis policy") do
      Ratings::TasteProfiling::ProcessPendingProfileRefreshes.call(job_id: SecureRandom.uuid, client:)
    end
  end

  def rating_under_previous_policy(title)
    film = Registry::Film.create!(title:).tap { |created_film| @film_ids << created_film.id }
    Registry::FilmQuality.create!(film:, quality: @quality)
    rating_film = Ratings::RatingFilm.create!(user: @user, film:)
    rating = rating_film.submit_rating!(value: Ratings::Rating::Values::BRILLIANT, notes: "The dread worked.")
    client = Object.new
    client.define_singleton_method(:configuration) { { "model" => "jev-1.14.0" } }
    client.define_singleton_method(:answer) do |questions:, **|
      { "model" => "jev-1.14.0", "usage" => { "input_tokens" => 10, "output_tokens" => 2 },
        "answers" => questions.keys.index_with { { "type" => "noul", "noul" => 0.1 } } }
    end
    stub_const(Ratings::QualityScoring::CheckJournalEvidence, :CURRENT_VERSION, "1") do
      Ratings::QualityScoring::ScoreRatingQualities.call(rating_id: rating.id, client:, tracer_provider: nil)
    end
    rating
  end
end
