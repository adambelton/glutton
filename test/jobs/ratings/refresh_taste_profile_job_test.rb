require "test_helper"
require_relative "../../support/capturing_activity_exporter"
require Rails.root.join("test/support/taste_profile_transport_stub")
require "opentelemetry/instrumentation/active_job/handlers"

class Ratings::RefreshTasteProfileJobTest < ActiveSupport::TestCase
  include TasteProfileTransportStub
  Job = Ratings::RefreshTasteProfileJob
  Dispatcher = Ratings::DispatchPendingProfileRefreshesJob
  ManualRefresh = Ratings::TasteProfiling::RefreshOwnTasteProfile

  setup do
    @job_adapter = Job.queue_adapter
    @dispatcher_adapter = Dispatcher.queue_adapter
    @existing_jobs = GoodJob::Job.ids
    Job.queue_adapter = :good_job
    Dispatcher.queue_adapter = :good_job
  end

  teardown do
    Job.queue_adapter = @job_adapter
    Dispatcher.queue_adapter = @dispatcher_adapter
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
    assert_nil Ratings::TasteProfile.find_by(user: viewer)&.current_revision
    assert_equal :provider_failure, perform_refresh.unhandled_error.reason
    assert_equal pending.generation, pending.reload.generation
    assert_nil pending.processing_job_id

    travel 15.minutes
    dispatch
    assert_nil perform_refresh.unhandled_error
    assert_equal [ [ "Latest journal evidence", "Other journal evidence" ] ] * 2, calls
    refute Ratings::TasteProfileRefreshRequest.exists?(user: viewer)
    revision = Ratings::TasteProfile.find_by!(user: viewer).current_revision
    assert_equal revision.id, Ratings::RatingQualityScoringRequest.find_by!(user: viewer).taste_profile_revision_id
  end

  test "domain rejection fails the worker and preserves the request for the next dispatch" do
    previous_tracer = ActivityMonitoring.operation_tracer
    exporter = OpenTelemetry::SDK::Trace::Export::InMemorySpanExporter.new
    provider = OpenTelemetry::SDK::Trace::TracerProvider.new
    provider.add_span_processor(OpenTelemetry::SDK::Trace::Export::SimpleSpanProcessor.new(exporter))
    ActivityMonitoring.operation_tracer = provider.tracer(ActivityMonitoring::Scopes::OPERATIONS)
    tracer = provider.tracer(ActivityMonitoring::Scopes::ACTIVE_JOB)

    # Use the same perform subscriber as production, without installing global callbacks.
    active_job = OpenTelemetry::Instrumentation::ActiveJob
    handler = active_job::Handlers::Perform.new(active_job, active_job::Mappers::Attribute.new,
      { span_naming: :job_class, propagation_style: :child })
    handler.define_singleton_method(:tracer) { tracer }
    handler.define_singleton_method(:start_span) do |name, id, payload|
      payload.fetch(:job).define_singleton_method(:__otel_headers) { {} }
      super(name, id, payload)
    end
    subscription = ActiveSupport::Notifications.subscribe("perform.active_job", handler)

    viewer = Identity::UserGuest.create!
    first = add_profile_evidence(viewer, notes: "The silence made the scene tense.")
    second = add_profile_evidence(viewer, notes: "The pauses gave the scene weight.")
    pending = Ratings::TasteProfileRefreshRequest.find_by!(user: viewer)
    generation = pending.generation
    profile = "Silence can build tension."
    install_provider do
      synthesis.merge("profile" => profile, "summary" => "You enjoy quiet tension.",
        "conclusions" => [ { "anchor" => profile, "claim" => profile, "explanation" => "Both films use silence.",
          "citations" => [ { "rating_id" => first.id, "quote" => "The withheld soundtrack" },
            { "rating_id" => second.id, "quote" => second.notes } ] } ])
    end

    dispatch
    failed_job = jobs.sole
    error = perform_refresh.unhandled_error
    assert_equal :invalid_response, error.reason
    assert error.domain_rejection?
    assert failed_job.reload.finished?
    assert_equal generation, pending.reload.generation
    assert_nil pending.processing_job_id
    assert_nil pending.processing_generation
    assert_nil Ratings::TasteProfile.find_by(user: viewer)&.current_revision

    operation = exporter.finished_spans.find { |span| span.name == "refresh taste profile" }
    worker = exporter.finished_spans.find { |span| span.name == "#{Job.name} process" }
    assert_equal worker.span_id, operation.parent_span_id
    assert_equal "rejected", operation.attributes.fetch(ActivityMonitoring::Attributes::OUTCOME)
    assert_equal OpenTelemetry::Trace::Status::UNSET, operation.status.code
    assert_equal OpenTelemetry::Trace::Status::ERROR, worker.status.code

    refute Ratings::TasteProfile.exists?(user: viewer)
    install_provider { synthesis }
    travel 15.minutes
    dispatch
    assert_nil perform_refresh(jobs.unfinished).unhandled_error
    refute Ratings::TasteProfileRefreshRequest.exists?(user: viewer)
    assert Ratings::TasteProfile.find_by!(user: viewer).current_revision
  ensure
    ActiveSupport::Notifications.unsubscribe(subscription) if subscription.present?
    ActivityMonitoring.operation_tracer = previous_tracer
    provider&.shutdown
  end

  test "scheduled recovery reprocesses saved inference after a citation processing defect" do
    viewer = Identity::UserGuest.create!
    2.times { add_profile_evidence(viewer) }
    pending = Ratings::TasteProfileRefreshRequest.find_by!(user: viewer)
    generation = pending.generation
    calls = 0
    install_provider do |input|
      calls += 1
      text = "You like quiet dread."
      synthesis.merge("profile" => text, "summary" => text, "conclusions" => [
        { "anchor" => text, "claim" => text, "explanation" => "Two journals.", "citations" => profile_citations(input) }
      ])
    end
    refresh = Ratings::TasteProfiling::RefreshTasteProfile
    faulty_processor = Class.new(refresh::BuildTasteProfileSynthesis) do
      def call
        raise IOError, "Injected processing failure"
      end
    end
    dispatch
    stub_const(refresh, :BuildTasteProfileSynthesis, faulty_processor) do
      assert_instance_of IOError, perform_refresh.unhandled_error
    end
    profile = Ratings::TasteProfile.find_by!(user: viewer)
    inference = profile.inferences.sole
    assert_nil profile.current_revision
    assert_nil Ratings::TasteProfiling::ViewTasteProfile.summary_preview(user_id: viewer.id).fetch(:summary)
    assert_nil Ratings::TasteProfiling::ViewTasteProfile.inspect_saved(user_id: viewer.id).fetch(:profile)
    assert_equal generation, pending.reload.generation
    travel 15.minutes
    dispatch
    assert_nil perform_refresh(jobs.unfinished).unhandled_error
    assert_equal 1, calls
    assert_equal inference, profile.revisions.sole.taste_profile_inference
    refute Ratings::TasteProfileRefreshRequest.exists?(user: viewer)
  end

  test "malformed output stays out of logs, job records and spans" do
    assert_private_failure(:unexpected_failure) do |marker|
      body = profile_response(synthesis).merge("output" => marker)
      install_profile_transport { [ 200, body ] }
    end
  end

  test "a null in a nested explanation fails before JSONB storage" do
    assert_private_failure(:unstorable_response) do |marker|
      install_provider do |input|
        text = "You enjoy slow builds."
        synthesis.merge("profile" => text, "summary" => text, "conclusions" => [
          { "anchor" => text, "claim" => text, "explanation" => "#{marker}\0", "citations" => profile_citations(input) }
        ])
      end
    end
  end

  test "response metadata must also be representable in JSONB" do
    assert_private_failure(:unstorable_response) do |marker|
      install_provider { synthesis.merge("model" => "#{marker}\0") }
    end
  end

  test "unexpected native failure stays out of logs, job records and spans" do
    assert_private_failure(:unexpected_failure) do |marker|
      install_profile_transport { raise RuntimeError, marker }
    end
  end

  test "local result handling errors remain diagnosable after generation" do
    viewer = Identity::UserGuest.create!
    2.times { add_profile_evidence(viewer) }
    install_provider { synthesis }
    dispatch
    refresh = Ratings::TasteProfiling::RefreshTasteProfile
    specialist = refresh::TasteProfileSpecialist
    original = specialist.method(:parse_result)
    specialist.define_singleton_method(:parse_result) { |_| raise KeyError, "Missing local result setting" }
    error = perform_refresh.unhandled_error
    assert_instance_of KeyError, error
    assert_equal "Missing local result setting", error.message
  ensure
    specialist.define_singleton_method(:parse_result, original) if original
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
    assert_nil perform_refresh.unhandled_error
    pending = Ratings::TasteProfileRefreshRequest.find_by!(user: viewer)
    refute_equal first_generation, pending.generation
    assert_nil pending.processing_job_id
    assert_nil Ratings::TasteProfile.find_by(user: viewer)&.current_revision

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

  def assert_private_failure(reason)
    viewer = Identity::UserGuest.create!
    add_profile_evidence(viewer)
    Job.perform_now(viewer.id, manual: false)
    profile = Ratings::TasteProfile.find_by!(user: viewer)
    previous = profile.current_revision
    add_profile_evidence(viewer)
    pending = Ratings::TasteProfileRefreshRequest.find_by!(user: viewer)
    generation = pending.generation
    dispatch
    failed_job = jobs.sole
    marker = "SYNTHETIC_PRIVATE_PROFILE_OUTPUT_72f19"
    yield marker

    log = StringIO.new
    logger = ActiveSupport::Logger.new(log)
    previous_llm_logger = RubyLLM.config.logger
    # Keep native logging at its configured level. Transport debug includes raw exceptions.
    RubyLLM.config.logger = ActiveSupport::Logger.new(log, level: RubyLLM.config.log_level)
    Rails.logger.broadcast_to(logger)
    previous_provider = OpenTelemetry.tracer_provider
    previous_tracer = ActivityMonitoring.operation_tracer
    exporter = OpenTelemetry::SDK::Trace::Export::InMemorySpanExporter.new
    provider = OpenTelemetry::SDK::Trace::TracerProvider.new
    provider.add_span_processor(OpenTelemetry::SDK::Trace::Export::SimpleSpanProcessor.new(exporter))
    OpenTelemetry.tracer_provider = provider
    ActivityMonitoring.operation_tracer = provider.tracer(ActivityMonitoring::Scopes::OPERATIONS)

    error = perform_refresh.unhandled_error
    assert_equal reason, error.reason
    refute error.domain_rejection?
    assert_nil error.cause
    assert failed_job.reload.error.present?
    refute_includes failed_job.error, marker
    execution = failed_job.executions.sole
    assert_predicate execution.error, :present?
    refute_includes execution.error, marker
    refute_includes log.string, marker
    spans = exporter.finished_spans
    assert spans.any? { |span| span.name.start_with?("chat ") }
    assert_equal OpenTelemetry::Trace::Status::ERROR, spans.find { |span| span.name == "refresh taste profile" }.status.code
    capture = CapturingActivityExporter.new(endpoint: "http://localhost:4318/v1/traces", compression: "none")
    assert_equal OpenTelemetry::SDK::Trace::Export::SUCCESS, capture.export(spans)
    refute_includes capture.wire_payload, marker
    assert_equal previous, profile.reload.revisions.sole
    assert_empty profile.inferences
    assert_equal generation, pending.reload.generation
    assert_nil pending.processing_job_id
  ensure
    OpenTelemetry.tracer_provider = previous_provider if previous_provider
    ActivityMonitoring.operation_tracer = previous_tracer if provider
    provider&.shutdown
    Rails.logger.stop_broadcasting_to(logger) if logger
    RubyLLM.config.logger = previous_llm_logger if logger
  end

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
    install_profile_transport(&profile_responder(->(input:, **) { answer.call(input) }))
  end

  def synthesis
    { "model" => "stub", "profile" => "", "summary" => "", "conclusions" => [],
      "usage" => { "input" => 10, "output" => 2 } }
  end
end
