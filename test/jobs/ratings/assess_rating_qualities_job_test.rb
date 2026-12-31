require "test_helper"
require Rails.root.join("test/support/ratings_evidence_stub")

class Ratings::AssessRatingQualitiesJobTest < ActiveSupport::TestCase
  include RatingsEvidenceStub
  Job = Ratings::AssessRatingQualitiesJob

  setup do
    @adapter = Job.queue_adapter
    Job.queue_adapter = :good_job
    stub_provider { flunk "Unexpected TypeSafe request" }
    @user = Identity::UserGuest.create!
    film = Registry::Film.create!(title: "Assessed film")
    @rating_film = Ratings::RatingFilm.create!(user: @user, film:)
    @quality = quality_categories(:tone).qualities.create!(name: "Dread")
    observed_film_quality(film:, quality: @quality)
  end

  teardown do
    Job.queue_adapter = @adapter
  end

  test "submission and revision enqueue only the exact saved rating IDs" do
    first = submit
    replacement = revise(first)

    assert_equal [ [ first.id ], [ replacement.id ] ],
      jobs.order(:created_at).map { |job| job.serialized_params.fetch("arguments") }
  end

  test "invalid saves and caller rollback leave no durable job" do
    assert_no_difference [ -> { jobs.count }, -> { Ratings::Rating.count } ] do
      assert_raises(ActiveRecord::RecordInvalid) { submit(value: "invalid") }

      Ratings::Rating.transaction(requires_new: true) do
        first = submit
        revise(first)
        assert_equal 2, jobs.count
        raise ActiveRecord::Rollback
      end
    end
  end

  test "an enqueue error rolls back the rating, expressions and Library event" do
    failing_adapter = ActiveJob::QueueAdapters::TestAdapter.new
    failing_adapter.define_singleton_method(:enqueue) { |_| raise ActiveJob::EnqueueError, "Queue write failed" }
    Job.queue_adapter = failing_adapter

    assert_no_difference [ "Ratings::Rating.count", "DomainEvents::DomainEvent.count" ] do
      assert_raises(ActiveJob::EnqueueError) { submit(expressions: [ "Dread builds slowly." ]) }
    end
  end

  test "overlapping delivery waits and then reuses the completed assessment" do
    rating = submit(expressions: [ "Dread builds slowly." ])
    duplicate = Job.enqueue!(rating.id)
    queued = Ratings::QualityScoring::FlowQualityActivity.call(user_id: @user.id, since: 15.minutes.ago, rating_ids: [ rating.id ])
    assert_equal :processing, queued.fetch(:quality_state)
    assert_equal @rating_film.film.title, queued.fetch(:quality_film)
    requests = 0
    stub_provider do |questions:, **|
      requests += 1
      assert_equal 1, requests
      assert_equal :processing, Ratings::QualityScoring::FlowQualityActivity.call(user_id: @user.id, since: 15.minutes.ago, rating_ids: [ rating.id ]).fetch(:quality_state)
      assert perform_next.retried?
      assert_nil jobs.find_by!(active_job_id: duplicate.job_id).finished_at
      { "model" => "jev-1.14.0", "usage" => { "input_tokens" => 10, "output_tokens" => 2 },
        "answers" => questions.keys.index_with { |id| { "type" => "noul", "noul" => (id.end_with?("_reinforces") ? 0.9 : 0.1) } } }
    end

    assert_nil perform_next.unhandled_error
    travel 1.minute do
      assert_nil perform_next.unhandled_error
      assert_empty jobs.unfinished
    end
    assert_equal 1, requests
    assessment = rating.rating_quality_assessments.sole
    assert_equal [ [ @quality.id, 5 ] ], assessment.rating_qualities.pluck(:quality_id, :score)
    feedback = Ratings::QualityScoring::FlowQualityActivity.call(user_id: @user.id, since: 15.minutes.ago, rating_ids: [ rating.id ])
    assert_equal :complete, feedback.fetch(:quality_state)
    assert_equal [ { quality_id: @quality.id, name: @quality.name, delta: 5, source: "rating_journal" } ], feedback.fetch(:quality_change_groups).sole.fetch(:changes)
  end

  test "superseded and missing ratings finish without assessment, and the current version receives baseline scores" do
    first = submit(expressions: [ "Dread builds slowly." ])
    replacement = revise(first)
    Job.enqueue!(Ratings::Rating.maximum(:id) + 1)

    3.times { perform_next }

    assert_empty jobs.unfinished
    assert jobs.all?(&:succeeded?)
    assert_empty first.rating_quality_assessments
    assessment = replacement.rating_quality_assessments.sole
    assert_nil assessment.journal_judgment
    assert_equal [ [ @quality.id, 2 ] ], assessment.rating_qualities.pluck(:quality_id, :score)
  end

  test "a provider timeout leaves a failed job and no partial scores or pending retry" do
    rating = submit(expressions: [ "Dread builds slowly." ])
    stub_provider { |**| raise Net::ReadTimeout }

    perform_next

    assert_empty jobs.unfinished
    assert_includes jobs.sole.error, "(timeout)"
    assert_empty rating.rating_quality_assessments
    assert_empty rating.rating_qualities
  end

  test "a journal scope queues all current note assessments and replaces their scores without a profile" do
    rating = submit(value: Ratings::Rating::Values::NOT_FOR_ME, expressions: [ "I wanted the dread to build longer." ])
    handled_film = Registry::Film.create!(title: "Current journal policy")
    plain_film = Registry::Film.create!(title: "Rating only")
    [ handled_film, plain_film ].each { |film| observed_film_quality(film:, quality: @quality) }

    calls = 0
    stub_provider do |questions:, **|
      calls += 1
      { "model" => "jev-1.14.0", "usage" => { "input_tokens" => 10, "output_tokens" => 2 },
        "answers" => questions.keys.index_with { |id| { "type" => "noul", "noul" => (id.end_with?("_praises_execution") ? 0.9 : 0.1) } } }
    end
    stub_const(Ratings::QualityScoring::ScoreRatingQualities::JournalEvidenceJudge, :VERSION, "1") do
      assert_nil perform_next.unhandled_error
    end
    previous = rating.rating_quality_sets.sole
    assert_equal [ 3 ], previous.rating_qualities.pluck(:score)

    @rating_film = Ratings::RatingFilm.create!(user: @user, film: handled_film)
    handled = submit(expressions: [ "The sound was unsettling." ])
    @rating_film = Ratings::RatingFilm.create!(user: @user, film: plain_film)
    submit
    2.times { assert_nil perform_next.unhandled_error }

    Ratings::QualityScoring::EnqueueRatingQualityReassessments.enqueue!(scope: "journal")
    assert_equal [ rating.id, handled.id ].sort, jobs.unfinished.map { |job| job.serialized_params.fetch("arguments").first }.sort
    2.times { assert_nil perform_next.unhandled_error }
    assert_equal 3, calls
    assert_equal 2, rating.rating_quality_sets.count
    assert_equal 1, handled.rating_quality_sets.count
    assert_equal [ 3 ], rating.reload.current_rating_quality_set.rating_qualities.pluck(:score)
    assert_equal [ 3 ], previous.rating_qualities.pluck(:score)
    assert_empty jobs.unfinished
  end

  test "policy reconciliation reads across database batches and enqueues individual ratings" do
    ratings = [ submit(expressions: [ "The dread worked." ]) ]
    other_film = Registry::Film.create!(title: "Second film")
    observed_film_quality(film: other_film, quality: @quality)
    @rating_film = Ratings::RatingFilm.create!(user: @user, film: other_film)
    ratings << submit(expressions: [ "The dread worked here too." ])
    stub_provider do |questions:, **|
      { "model" => "jev-1.14.0", "usage" => { "input_tokens" => 10, "output_tokens" => 2 },
        "answers" => questions.keys.index_with { { "type" => "noul", "noul" => 0.1 } } }
    end
    stub_const(Ratings::QualityScoring::ScoreRatingQualities::JournalEvidenceJudge, :VERSION, "1") do
      2.times { assert_nil perform_next.unhandled_error }
    end

    stub_const(Ratings::QualityScoring::EnqueueRatingQualityReassessments, :BATCH_SIZE, 1) do
      Ratings::QualityScoring::EnqueueRatingQualityReassessments.enqueue!(scope: "journal")
    end
    queued_jobs = jobs.unfinished.map(&:serialized_params)
    assert_equal [ Job.name, Job.name ], queued_jobs.pluck("job_class")
    assert_equal ratings.map { |rating| [ rating.id ] }.sort, queued_jobs.pluck("arguments").sort
    2.times { assert_nil perform_next.unhandled_error }

    assert_empty jobs.unfinished
    ratings.each { |rating| assert_equal 2, rating.rating_quality_assessments.count }
  end

  test "authorised scoring and composition populations use the ordinary job even after compatible applications" do
    rating = submit(expressions: [ "Quiet dread." ])
    calls = 0
    stub_provider do |questions:, **|
      calls += 1
      { "model" => "jev-1.14.0", "usage" => { "input_tokens" => 10, "output_tokens" => 2 },
        "answers" => questions.keys.index_with { { "type" => "noul", "noul" => 0.1 } } }
    end
    assert_nil perform_next.unhandled_error
    enqueue = Ratings::QualityScoring::EnqueueRatingQualityReassessments
    assert_equal 0, enqueue.enqueue!(scope: "profile").fetch(:eligible)
    assert_raises(ArgumentError) { enqueue.enqueue!(scope: "unknown") }
    stub_const(Ratings::RatingQualityScores, :VERSION, "2") do
      2.times do
        assert_equal 1, enqueue.enqueue!(scope: "scoring").fetch(:enqueued)
        assert_nil perform_next.unhandled_error
      end
      assert_equal 1, rating.rating_quality_assessments.count
      assert_equal 2, rating.rating_quality_sets.count
      stub_const(Ratings::QualityScoring::ScoreRatingQualities::AssessRatingQualities, :VERSION, "2") do
        assert_equal 1, enqueue.enqueue!(scope: "composition").fetch(:enqueued)
        assert_nil perform_next.unhandled_error
      end
    end
    assert_equal 1, calls
    assert_equal 2, rating.rating_quality_assessments.count
    assert_equal 3, rating.rating_quality_sets.count
  end

  private

  def submit(value: Ratings::Rating::Values::BRILLIANT, expressions: [])
    Ratings::RatingRecording::SubmitRating.call(user_id: @user.id, rating_film_id: @rating_film.id, value:, notes: expressions.join("\n\n").presence)
  end

  def revise(rating)
    Ratings::RatingRecording::ReviseRating.call(user_id: @user.id, rating_film_id: @rating_film.id,
      previous_rating_id: rating.id, value: Ratings::Rating::Values::BRILLIANT)
  end

  def jobs
    GoodJob::Job.where(queue_name: "ratings_assessment")
  end

  def perform_next
    with_typesafe_http(@ratings_http) { jobs.perform_with_lock(lock_id: SecureRandom.uuid, lock_strategy: :skiplocked) }
  end

  def stub_provider(&answer)
    @ratings_http = ratings_http(&answer)
  end
end
