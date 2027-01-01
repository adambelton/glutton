require "test_helper"
require Rails.root.join("test/support/taste_profile_transport_stub")

class Ratings::ProfileSynthesisExecutionTest < ActiveSupport::TestCase
  include TasteProfileTransportStub

  self.use_transactional_tests = false

  setup do
    @legacy = JSON.parse(file_fixture("profile_legacy_requests.json").read)
    @owner = Identity::UserGuest.create!
    @ratings = [
      add_profile_evidence(@owner, notes: "L’effroi grew with each silence."),
      add_profile_evidence(@owner, notes: "The silence kept me on edge.")
    ]
    @film_ids = @ratings.map { |rating| rating.rating_film.film_id }
  end

  teardown do
    Identity::User.find_by(id: @owner.id)&.destroy_with_activity!
    @film_ids.each { |id| Registry::Film.find_by(id:)&.destroy! }
  end

  test "an observed no-pattern result keeps its empty summary and can subsequently clear" do
    profile = Ratings::TasteProfile.create!(user: @owner)
    evidence = Ratings::TasteProfiling::RefreshTasteProfile::JournalEvidence.capture(user_id: @owner.id)
    references = evidence.notes.map { |note| note.slice("rating_id", "film_id", "film_title", "film_release_date") }
    revision = profile.revisions.create!(journal_references: references, profile: "", summary: "")
    refute revision.cleared?
    assert_equal "", Ratings::TasteProfiling::ViewTasteProfile.summary_preview(user_id: @owner.id).fetch(:summary)
    second = @ratings.last
    second.rating_film.revise_rating!(previous_rating_id: second.id, value: second.value, notes: nil)
    with_profile_transport(->(*) { flunk "Unexpected inference" }) do
      cleared = Ratings::TasteProfiling::RefreshTasteProfile.call(user_id: @owner.id)
      refute_equal revision, cleared
      assert_empty cleared.profile
      assert cleared.cleared?
      assert_nil cleared.taste_profile_synthesis.taste_profile_inference
    end
  end

  test "a citation rejection and a technical rejection have distinct operation outcomes" do
    previous_tracer = ActivityMonitoring.operation_tracer
    exporter = OpenTelemetry::SDK::Trace::Export::InMemorySpanExporter.new
    provider = OpenTelemetry::SDK::Trace::TracerProvider.new
    provider.add_span_processor(OpenTelemetry::SDK::Trace::Export::SimpleSpanProcessor.new(exporter))
    ActivityMonitoring.operation_tracer = provider.tracer(ActivityMonitoring::Scopes::OPERATIONS)

    body = with_text(JSON.generate(profile: "Example claim.", summary: "Example summary.",
      conclusions: [ { anchor: "Example claim.", claim: "Example", explanation: "Example",
        citations: [ { rating_id: @ratings.first.id, quote: "Missing quotation" } ] } ]))
    error = assert_raises(Ratings::Errors::TasteProfileRefreshFailed) do
      refresh_with_profile_transport(user_id: @owner.id, responder: ->(*) { [ 200, body ] })
    end
    assert_equal :invalid_response, error.reason
    assert error.domain_rejection?

    add = add_profile_evidence(@owner)
    @film_ids << add.rating_film.film_id
    error = assert_raises(Ratings::Errors::TasteProfileRefreshFailed) do
      refresh_with_profile_transport(user_id: @owner.id, responder: ->(*) { [ 200, body.merge("status" => "incomplete") ] })
    end
    assert_equal :invalid_response, error.reason
    refute error.domain_rejection?
    rejected, failed = exporter.finished_spans.select { |span| span.name == "refresh taste profile" }
    assert_equal "rejected", rejected.attributes.fetch(ActivityMonitoring::Attributes::OUTCOME)
    assert_equal OpenTelemetry::Trace::Status::UNSET, rejected.status.code
    assert_equal OpenTelemetry::Trace::Status::ERROR, failed.status.code
    refute failed.attributes.key?(ActivityMonitoring::Attributes::OUTCOME)
    refute_includes exporter.finished_spans.map(&:attributes).inspect, "Missing quotation"
    profile = Ratings::TasteProfile.find_by!(user: @owner)
    assert_nil profile.current_revision
    assert_equal 1, profile.inferences.count
  ensure
    ActivityMonitoring.operation_tracer = previous_tracer
    provider&.shutdown
  end

  test "a failed publication retains processing without a scoring request" do
    failure = -> { raise ActiveRecord::StatementInvalid, "injected publication failure" }
    Ratings::TasteProfileRevision.set_callback(:create, :after, failure)
    assert_raises(ActiveRecord::StatementInvalid) do
      refresh_with_profile_transport(user_id: @owner.id, responder: ->(*) { [ 200, empty_response ] })
    end

    profile = Ratings::TasteProfile.find_by!(user: @owner)
    assert_nil profile.current_revision
    assert_equal profile.inferences.sole, profile.syntheses.sole.taste_profile_inference
    refute Ratings::RatingQualityScoringRequest.exists?(user: @owner)
  ensure
    Ratings::TasteProfileRevision.skip_callback(:create, :after, failure, raise: false)
  end

  test "deletion replay removes the published synthesis and retained technical history" do
    password = "a long test passphrase"
    account = Identity::UserRegistered.create!(email_address: "profile-erasure@example.test", password:,
      password_confirmation: password, email_confirmed_at: Time.current)
    @film_ids.concat(Array.new(2) { add_profile_evidence(account).rating_film.film_id })
    # Historical storage contract. Current synthesis never creates these rows.
    execution = Foundation::AI::Execution.create!(user: account, business_operation_id: SecureRandom.uuid,
      specialist: "LegacyProfile", specialist_operation: "obtain_taste_profile_inference", resolved_provider: "openai",
      resolved_model: "gpt-6.1-terra", started_at: Time.current)
    attempt = execution.attempts.create!(provider: "openai", model: "gpt-6.1-terra", started_at: Time.current)
    content = Foundation::AI::ExecutionContent.create!(execution:, input: { "historical" => "synthetic" })
    revision = refresh_with_profile_transport(user_id: account.id, responder: ->(*) { [ 200, empty_response ] })
    assert_equal execution, Foundation::AI::Execution.where(user: account).sole
    inference_id = revision.taste_profile_synthesis.taste_profile_inference_id
    log = Struct.new(:account_ids).new([ account.deletion_replay_id ])

    assert_equal 1, Identity::AccountAdministration::ReplayAccountDeletions.new(deletion_log: log).call
    refute Ratings::TasteProfileInference.exists?(inference_id)
    refute Ratings::TasteProfileSynthesis.exists?(revision.taste_profile_synthesis_id)
    refute Ratings::TasteProfileRevision.exists?(revision.id)
    refute Foundation::AI::Execution.exists?(execution.id)
    refute Foundation::AI::ExecutionAttempt.exists?(attempt.id)
    refute Foundation::AI::ExecutionContent.exists?(content.id)
  ensure
    Identity::User.find_by(id: account.id)&.destroy_with_activity! if account.present?
  end

  test "restore replay deletes unpublished inference and synthesis and prevents later acceptance" do
    password = "a long test passphrase"
    viewer = Identity::UserRegistered.create!(email_address: "unpublished-erasure@example.test", password:,
      password_confirmation: password, email_confirmed_at: Time.current)
    @film_ids.concat(Array.new(2) { add_profile_evidence(viewer).rating_film.film_id })
    refresh = Ratings::TasteProfiling::RefreshTasteProfile
    evidence = refresh::JournalEvidence.capture(user_id: viewer.id)
    inference = with_profile_transport(->(*) { [ 200, empty_response ] }) do
      refresh::ObtainTasteProfileInference.new(user_id: viewer.id, revision: nil, evidence:)
        .call(business_operation_id: SecureRandom.uuid, context: nil)
    end
    synthesis = refresh::BuildTasteProfileSynthesis.new(user_id: viewer.id, inference:, evidence:).call
    assert_nil synthesis.taste_profile.current_revision
    log = Struct.new(:account_ids).new([ viewer.deletion_replay_id ])
    replay = Identity::AccountAdministration::ReplayAccountDeletions.new(deletion_log: log)
    assert_equal 1, replay.call
    assert_equal 0, replay.call
    refute Ratings::TasteProfileInference.exists?(inference.id)
    refute Ratings::TasteProfileSynthesis.exists?(synthesis.id)
    refute Ratings::TasteProfile.exists?(inference.taste_profile_id)
    assert_raises(Identity::Errors::Unavailable) { refresh::PublishTasteProfile.call(user_id: viewer.id, synthesis:) }
    assert_equal 2, Ratings::Rating.current_for_user(@owner.id).count
  ensure
    Identity::User.find_by(id: viewer.id)&.destroy_with_activity! if viewer.present?
  end

  test "owner deletion between commits prevents synthesis and removes unaccepted inference" do
    refresh = Ratings::TasteProfiling::RefreshTasteProfile
    evidence = refresh::JournalEvidence.capture(user_id: @owner.id)
    inference = with_profile_transport(->(*) { [ 200, empty_response ] }) do
      refresh::ObtainTasteProfileInference.new(user_id: @owner.id, revision: nil, evidence:)
        .call(business_operation_id: SecureRandom.uuid, context: nil)
    end
    @owner.destroy_with_activity!
    refute Ratings::TasteProfileInference.exists?(inference.id)
    assert_raises(Identity::Errors::Unavailable) do
      refresh::BuildTasteProfileSynthesis.new(user_id: @owner.id, evidence:, inference:).call
    end
    refute Ratings::TasteProfile.exists?(inference.taste_profile_id)
  end

  test "deleting a viewer during the native call prevents publication" do
    assert_raises(Identity::Errors::Unavailable) do
      refresh_with_profile_transport(user_id: @owner.id, responder: lambda do |*|
        @owner.destroy_with_activity!
        [ 200, empty_response ]
      end)
    end
    refute Ratings::TasteProfile.exists?(user: @owner)
  end

  test "an explicit context selects its transport and credentials before generation" do
    boundary = []
    requests = []
    adapter = Class.new(Faraday::Adapter) do
      define_method(:call) do |env|
        requests << JSON.parse(env.body)
        boundary << env.request_headers.fetch("Authorization")
        super(env)
        save_response(env, 200, JSON.generate({
          "model" => "gpt-6.1-terra", "status" => "completed",
          "usage" => { "input_tokens" => 100, "output_tokens" => 20,
            "input_tokens_details" => { "cached_tokens" => 30 }, "output_tokens_details" => { "reasoning_tokens" => 7 } },
          "output" => [ { "type" => "message", "content" => [
            { "type" => "output_text", "text" => '{"profile":"","summary":"","conclusions":[]}' }
          ] } ]
        }), { "Content-Type" => "application/json" })
        @app.call(env)
      end
    end
    context = RubyLLM.context do |config|
      config.openai_api_key = "isolated-profile-key"
      config.faraday_adapter = adapter
    end
    revision = Ratings::TasteProfiling::RefreshTasteProfile.call(user_id: @owner.id, context:)
    assert_equal [ "Bearer isolated-profile-key" ], boundary
    request = requests.sole
    assert_equal @legacy.fetch("request").fetch("instructions"), request.fetch("instructions")
    inference = revision.taste_profile_synthesis.taste_profile_inference
    assert_equal request.fetch("model"), inference.model
    assert_equal [ false, [ "reasoning.encrypted_content" ], false, 3_200 ],
      request.values_at("stream", "include", "store", "max_output_tokens")
    assert_equal true, request.dig("text", "format", "strict")
    assert_equal [ "low", 3_200, 4_000_000 ],
      revision.taste_profile_synthesis.taste_profile_inference.provenance.dig("settings").values_at(
        "effort", "max_output_tokens", "maximum_request_bytes")
    assert_equal @ratings.map(&:id), profile_input(request).fetch("note_changes").pluck("after_rating_id")
    assert_equal({ "input" => 100, "output" => 20 }, revision.taste_profile_synthesis.taste_profile_inference.provenance.dig("usage"))
    assert_in_delta 0.0001715, revision.taste_profile_synthesis.taste_profile_inference.provenance.dig("estimated_cost_usd"), 0.000000001
  end

  test "explicit missing credentials cannot use the global profile key" do
    context = RubyLLM.context { |config| config.openai_api_key = nil }
    responder = ->(*) { flunk "A credential-free context reached transport" }
    with_profile_transport(responder) do
      error = assert_raises(Ratings::Errors::TasteProfileRefreshFailed) do
        Ratings::TasteProfiling::RefreshTasteProfile.call(user_id: @owner.id, context:)
      end
      assert_equal :provider_failure, error.reason
    end
  end

  test "a rejected explicit credential is sent once without falling back" do
    context = RubyLLM.context { |config| config.openai_api_key = "wrong-profile-key" }
    observed = []
    responder = lambda do |request, *|
      observed << request["Authorization"]
      [ 401, { "error" => { "message" => "Synthetic credential rejection" } } ]
    end
    with_profile_transport(responder) do
      error = assert_raises(Ratings::Errors::TasteProfileRefreshFailed) do
        Ratings::TasteProfiling::RefreshTasteProfile.call(user_id: @owner.id, context:)
      end
      assert_equal :provider_failure, error.reason
    end
    assert_equal [ "Bearer wrong-profile-key" ], observed
  end

  test "unknown returned pricing preserves the validated usage and remains unknown" do
    revision = refresh_with_profile_transport(user_id: @owner.id, responder: ->(*) { [ 200, empty_response(model: "unpriced-model") ] })
    provenance = revision.taste_profile_synthesis.taste_profile_inference.provenance
    assert_equal({ "input" => 12, "output" => 4 }, provenance.fetch("usage"))
    assert_nil provenance.fetch("estimated_cost_usd")
  end

  test "malformed results, refusals and tool calls never replace a valid profile or continue" do
    current = refresh_with_profile_transport(user_id: @owner.id, responder: ->(*) { [ 200, empty_response ] })
    rating = @ratings.last
    rating.rating_film.revise_rating!(previous_rating_id: rating.id, value: rating.value, notes: "Revised note")
    replies = [
      [ 200, with_text('{"profile":7,"summary":"","conclusions":[]}') ],
      [ 200, empty_response.merge("status" => "incomplete") ],
      [ 200, with_text("", { "type" => "refusal", "refusal" => "refused" }) ],
      [ 200, empty_response.merge("output" => [ { "type" => "function_call", "call_id" => "call_1", "name" => "unexpected", "arguments" => "{}" } ]) ],
      [ 200, "{invalid" ],
      [ 302, empty_response ]
    ]
    replies.each do |reply|
      calls = 0
      error = assert_raises(Ratings::Errors::TasteProfileRefreshFailed) do
        refresh_with_profile_transport(user_id: @owner.id, responder: ->(*) { calls += 1; reply })
      end
      assert_equal :invalid_response, error.reason
      refute error.domain_rejection?
      assert_equal 1, calls
      assert_equal current, current.taste_profile.reload.current_revision
    end
  end

  private

  def empty_response(model: "gpt-6.1-terra")
    profile_response("model" => model, "usage" => { "input" => 12, "output" => 4 },
      "profile" => "", "summary" => "", "conclusions" => [])
  end

  def with_text(text, *parts)
    empty_response.merge("output" => [ { "type" => "message",
      "content" => [ { "type" => "output_text", "text" => text }, *parts ] } ])
  end
end
