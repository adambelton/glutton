require "test_helper"
require Rails.root.join("test/support/taste_profile_openai_stub")

class Foundation::EnqueuePostDeployJobsTest < ActiveSupport::TestCase
  include TasteProfileOpenaiStub

  COMMIT = "a" * 40
  SERVICE = Foundation::EnqueuePostDeployJobs
  JOB = Ratings::AssessRatingQualitiesJob

  setup do
    @adapter = JOB.queue_adapter
    JOB.queue_adapter = :good_job
    @user = Identity::UserGuest.create!
    @quality = quality_categories(:tone).qualities.create!(name: "Dread")
  end

  teardown do
    JOB.queue_adapter = @adapter
  end

  test "enqueues a stale rating assessment only once per verified commit" do
    rating = rating_under_previous_policy("Film to reassess")

    assert_difference [ -> { Foundation::PostDeployRun.count }, -> { GoodJob::Job.count } ], 1 do
      assert SERVICE.call(expected_commit: COMMIT, deployed_commit: COMMIT)
      refute SERVICE.call(expected_commit: COMMIT, deployed_commit: COMMIT)
    end
    assert_equal [ JOB.name, [ rating.id ] ], GoodJob::Job.sole.serialized_params.values_at("job_class", "arguments")
    receipt = Foundation::PostDeployRun.find_by!(commit_sha: COMMIT)
    assert_equal 1, receipt.rating_assessment_jobs_queued
    assert_equal 0, receipt.glutton_profile_refreshes_requested
  end

  test "records a profile refresh request separately from queued rating jobs" do
    publish_profile_under_previous_policy
    assert_no_difference -> { GoodJob::Job.count } do
      assert_difference -> { Ratings::TasteProfileRefreshRequest.count }, 1 do
        assert SERVICE.call(expected_commit: COMMIT, deployed_commit: COMMIT)
        refute SERVICE.call(expected_commit: COMMIT, deployed_commit: COMMIT)
      end
    end
    assert Ratings::TasteProfileRefreshRequest.exists?(user_id: @user.id)
    receipt = Foundation::PostDeployRun.find_by!(commit_sha: COMMIT)
    assert_equal 0, receipt.rating_assessment_jobs_queued
    assert_equal 1, receipt.glutton_profile_refreshes_requested
  end

  test "rejects the wrong release before enqueuing" do
    assert_no_difference [ -> { Foundation::PostDeployRun.count }, -> { GoodJob::Job.count } ] do
      assert_raises(ArgumentError) { SERVICE.call(expected_commit: COMMIT, deployed_commit: "b" * 40) }
    end
  end

  test "a verified commit with no work receives a check receipt" do
    assert_no_difference -> { GoodJob::Job.count } do
      assert SERVICE.call(expected_commit: COMMIT, deployed_commit: COMMIT)
      receipt = Foundation::PostDeployRun.find_by!(commit_sha: COMMIT)
      assert receipt.checked_at.present?
      assert_equal 0, receipt.rating_assessment_jobs_queued
      assert_equal 0, receipt.glutton_profile_refreshes_requested

      travel 1.minute do
        refute SERVICE.call(expected_commit: COMMIT, deployed_commit: COMMIT)
        assert_equal receipt.checked_at, receipt.reload.checked_at
      end
    end
  end

  test "a failed enqueue rolls back earlier queue writes and leaves the release eligible for retry" do
    first = rating_under_previous_policy("First film to reassess")
    second = rating_under_previous_policy("Second film to reassess")
    publish_profile_under_previous_policy
    adapter = JOB.queue_adapter.dup
    enqueue = adapter.method(:enqueue)
    adapter.define_singleton_method(:enqueue) do |job|
      raise ActiveJob::EnqueueError, "Queue write failed" if job.arguments == [ second.id ]

      enqueue.call(job)
    end
    JOB.queue_adapter = adapter

    assert_no_difference [ -> { Foundation::PostDeployRun.count }, -> { GoodJob::Job.count },
      -> { Ratings::TasteProfileRefreshRequest.count } ] do
      assert_raises(ActiveJob::EnqueueError) { SERVICE.call(expected_commit: COMMIT, deployed_commit: COMMIT) }
    end

    JOB.queue_adapter = :good_job
    assert SERVICE.call(expected_commit: COMMIT, deployed_commit: COMMIT)
    assert_equal [ [ first.id ], [ second.id ] ],
      GoodJob::Job.all.map { |job| job.serialized_params.fetch("arguments") }.sort
    receipt = Foundation::PostDeployRun.find_by!(commit_sha: COMMIT)
    assert_equal 2, receipt.rating_assessment_jobs_queued
    assert_equal 1, receipt.glutton_profile_refreshes_requested
  end

  test "pending migrations prevent delivery" do
    pool = ActiveRecord::Base.connection_pool
    original = pool.method(:migration_context)
    context = Object.new
    context.define_singleton_method(:open) { self }
    context.define_singleton_method(:pending_migrations) { [ Struct.new(:filename).new("pending_migration.rb") ] }
    pool.define_singleton_method(:migration_context) { context }

    assert_no_difference [ -> { Foundation::PostDeployRun.count }, -> { GoodJob::Job.count } ] do
      assert_raises(ActiveRecord::PendingMigrationError) { SERVICE.call(expected_commit: COMMIT, deployed_commit: COMMIT) }
    end
  ensure
    pool.define_singleton_method(:migration_context, original)
  end

  private

  def publish_profile_under_previous_policy
    add_profile_evidence(@user, notes: "The gradual build worked.")
    add_profile_evidence(@user, notes: "The shadows held my attention.")
    client = taste_profile_openai_stub(lambda do |**|
      { "model" => "stub", "profile" => "", "summary" => "", "conclusions" => [],
        "usage" => { "input" => 10, "output" => 2 } }
    end)
    stub_const(Ratings::TasteProfiling::GenerateTasteProfile, :INSTRUCTIONS, "Previous synthesis policy") do
      Ratings::TasteProfiling::ProcessProfileRefreshes.call(user_id: @user.id, client:)
    end
  end

  def rating_under_previous_policy(title)
    film = Registry::Film.create!(title:)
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
