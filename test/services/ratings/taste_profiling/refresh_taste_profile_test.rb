require "test_helper"
require_relative "../../../support/film_import_sources"

require Rails.root.join("test/support/taste_profile_transport_stub")

class Ratings::RefreshTasteProfileTest < ActiveSupport::TestCase
  include TasteProfileTransportStub
  include FilmImportSources
  setup do
    @user = Identity::UserGuest.create!
    @film = Registry::Film.create!(title: "A specific portrayal", release_date: Date.new(1982, 6, 25))
    @rating_film = Ratings::RatingFilm.create!(user: @user, film: @film)
  end

  test "delayed deliveries keep each submission trace and profile synthesis links both ratings" do
    original = ActivityMonitoring.operation_tracer
    exporter = OpenTelemetry::SDK::Trace::Export::InMemorySpanExporter.new
    provider = OpenTelemetry::SDK::Trace::TracerProvider.new
    provider.add_span_processor(ActivityMonitoring::Processor.new(exporter))
    ActivityMonitoring.operation_tracer = provider.tracer(ActivityMonitoring::Scopes::OPERATIONS)
    ratings = 2.times.map do |index|
      film = Registry::Film.create!(title: "Trace fixture #{index}")
      candidate = Ratings::RatingFilm.create!(user: @user, film:)
      ActivityMonitoring.trace_operation("submit rating") do
        Ratings::RatingRecording::SubmitRating.call(user_id: @user.id, rating_film_id: candidate.id,
          value: Ratings::Rating::Values::PRETTY_GOOD, notes: "Private note #{index}")
      end
    end

    worker_tracer = provider.tracer(ActivityMonitoring::Scopes::ACTIVE_JOB)
    worker_tracer.in_span("recovery sweep", kind: :consumer,
      attributes: { OpenTelemetry::SemConv::Incubating::CODE::CODE_NAMESPACE => DispatchDomainEventsJob.name }) do
      DispatchDomainEventsJob.perform_now
    end
    original_provider = OpenTelemetry.tracer_provider
    OpenTelemetry.tracer_provider = provider
    enqueue_parent = nil
    on_enqueue = lambda do |event|
      enqueue_parent = OpenTelemetry::Trace.current_span.context.span_id if event.payload[:job].is_a?(Ratings::ReassessRatingQualitiesJob)
    end
    revision = ActiveSupport::Notifications.subscribed(on_enqueue, "enqueue.active_job") do
      refresh { synthesis }
    end
    Ratings::ReassessRatingQualitiesJob.perform_now(@user.id, revision.id)
    provider.force_flush
    spans = exporter.finished_spans
    sweep = spans.find { |span| span.name == "recovery sweep" }
    assert_operator sweep.attributes.fetch(ActivityMonitoring::Attributes::DELIVERY_COUNT), :>, 0
    submissions = spans.select { |span| span.name == "Ratings::RatingRecording::SubmitRating.call" }
    assert_equal ratings.map(&:id), submissions.map { |span| span.attributes.fetch(ActivityMonitoring::Attributes::RATING_ID) }
    refresh_span = spans.select { |span| span.name == "refresh taste profile" }.sole
    assert_equal refresh_span.span_id, enqueue_parent
    model_span = spans.find { |span| span.attributes[ActivityMonitoring::Attributes::AI_EXECUTION_ID].present? }
    assert_equal refresh_span.trace_id, model_span.trace_id
    links = refresh_span.links
    assert_equal submissions.map(&:span_id).sort, links.map { |link| link.span_context.span_id }.sort
    deliveries = spans.select { |span| span.name == "deliver RatingSubmitted" }
    assert_equal submissions.map { |span| [ span.trace_id, span.span_id ] }.sort,
      deliveries.map { |span| [ span.trace_id, span.parent_span_id ] }.uniq.sort
    assert_equal ratings.map(&:id).sort, spans.select { |span| span.name == "reassess rating" }.map { |span| span.attributes.fetch(ActivityMonitoring::Attributes::RATING_ID) }.sort
    assert_not_includes spans.map(&:attributes).inspect, "Private note"
  ensure
    ActivityMonitoring.operation_tracer = original
    provider&.shutdown
    OpenTelemetry.tracer_provider = original_provider if original_provider
  end

  test "synthesis uses current original notes with film context and persists their provenance" do
    support = add_profile_evidence(@user)
    first = submit([ "Replaced evidence" ])
    current = revise(first, [ "  The quiet dread worked.\n" ])
    foreign = Ratings::RatingFilm.create!(user: Identity::UserGuest.create!, film: @film)
    foreign.submit_rating!(value: Ratings::Rating::Values::BRILLIANT, notes: "Other viewer")

    revision = refresh do |notes:, **|
      assert_nil notes.fetch("previous_profile")
      change = notes.fetch("note_changes").find { |entry| entry.fetch("film_id") == @film.id }
      assert_equal [ @film.id, @film.title, [], nil, current.notes, nil, current.id ],
        change.values_at("film_id", "film_title", "source_paragraphs", "before", "after", "before_rating_id", "after_rating_id")
      synthesis("  Likes quiet dread in this portrayal.  ").merge("raw_response" => "private provider detail")
    end

    assert_equal revision, current_revision
    assert_equal "Likes quiet dread in this portrayal.", revision.profile
    recorded_synthesis = revision.taste_profile_synthesis
    assert_equal @user.id, revision.taste_profile.user_id
    assert_equal revision.taste_profile, recorded_synthesis.taste_profile
    assert_equal revision.profile, recorded_synthesis.output.fetch("profile")
    notes = recorded_synthesis.output.fetch("evidence").find { |entry| entry.fetch("rating_id") == current.id }
    assert_equal [ support.notes, notes.fetch("text") ], revision.notes.pluck("text")
    assert_equal @film.id, notes.fetch("film_id")
    assert_equal "  The quiet dread worked.\n", notes.fetch("text")
    assert_equal synthesis.slice("model", "usage").merge("provider" => "openai"), recorded_synthesis.output.fetch("synthesis").slice("provider", "model", "usage")
    assert_raises(ActiveRecord::ReadOnlyRecord) { revision.save! }
    assert_raises(ActiveRecord::ReadOnlyRecord) { recorded_synthesis.save! }
  end

  test "OpenAI receives the reader-facing evidence instructions and publishes the anchored profile" do
    context = wikipedia_context(text: "The crew waits for a transmission.")
    film = Registry::Film.new(tmdb_id: 348).import!(tmdb_data: { title: "Dead Air", release_date: nil,
      tmdb_metadata: { "details" => {} } }, wikipedia_context: context)
    rating_film = Ratings::RatingFilm.create!(user: @user, film:)
    rating = rating_film.submit_rating!(value: Ratings::Rating::Values::BRILLIANT,
      notes: "I liked the long wait.\n\nThe anticipation worked.")
    support = add_profile_evidence(@user)
    request = nil
    narrative = "You enjoyed the dread built through anticipation in Dead Air. The long wait was part of the appeal for you."
    summary = "You enjoy a patient build to dread. The wait itself can be part of the appeal."
    conclusions = [
      { "anchor" => "You enjoyed the dread built through anticipation in Dead Air.", "claim" => "Anticipation can build dread the viewer enjoys.", "explanation" => "Both reactions connect the wait to anticipation.", "citations" => [ citation(rating.id, "The anticipation worked."), citation(support.id, support.notes) ] },
      { "anchor" => "The long wait was part of the appeal for you.", "claim" => "A long wait can work when it builds dread.", "explanation" => "The viewer explicitly praised the long wait.", "citations" => [ citation(rating.id, "I liked the long wait."), citation(support.id, support.notes) ] }
    ]
    responder = lambda do |http_request, url, connection|
      assert_equal "/v1/responses", url.path
      assert_equal [ 5, 60, 60, 0 ], [ connection.open_timeout, connection.read_timeout, connection.write_timeout, connection.max_retries ]
      request = JSON.parse(http_request.body).with_indifferent_access
      [ 200, profile_response("profile" => narrative, "conclusions" => conclusions, "summary" => summary,
        "model" => "resolved-luna", "usage" => { "input" => 300, "output" => 40 }) ]
    end
    revision = refresh_with_profile_transport(user_id: @user.id, responder:)
    output = revision.taste_profile_synthesis.output

    payload = JSON.parse(request.fetch(:input))
    assert_nil payload.fetch("previous_profile")
    assert_equal [ film.id, "Dead Air", context.fetch("source_paragraphs"), nil, rating.notes, nil, rating.id ],
      payload.fetch("note_changes").find { |change| change.fetch("film_id") == film.id }.values_at("film_id", "film_title", "source_paragraphs", "before", "after", "before_rating_id", "after_rating_id")
    assert_equal false, request.fetch(:store)
    assert_equal "gpt-6.1-terra", request.fetch(:model)
    assert_equal "low", request.dig(:reasoning, :effort)
    assert_equal 3_200, request.fetch(:max_output_tokens)
    assert_equal request.fetch(:model), output.dig("synthesis", "settings", "requested_model")
    assert_equal request.dig(:reasoning, :effort), output.dig("synthesis", "settings", "effort")
    assert_equal [ 20, nil ], output.fetch("evidence").pluck("source_revision_id")
    assert_equal "resolved-luna", output.dig("synthesis", "model")
    assert_match(/address the viewer directly in the second person/i, request.fetch(:instructions))
    assert_match(/at least two distinct films independently support/i, request.fetch(:instructions))
    assert_match(/only when a specific choice explains a condition or exception/i, request.fetch(:instructions))
    assert_match(/distinguish preferences for a quality from reactions to how a particular film executed it/i, request.fetch(:instructions))
    assert_match(/after you finish the full profile and its supported conclusions, write the preview/i, request.fetch(:instructions))
    assert_equal "2", output.dig("synthesis", "prompt", "version")
    assert_equal request.fetch(:instructions), output.dig("synthesis", "prompt", "instructions")
    assert_equal Digest::SHA256.hexdigest(request.fetch(:instructions)), output.dig("synthesis", "prompt", "sha256")
    assert_equal narrative, revision.profile
    assert_equal summary, revision.summary
    recorded_synthesis = revision.taste_profile_synthesis
    assert_equal JSON.parse(JSON.generate(request)),
      recorded_synthesis.input.sole.fetch("request")
    assert_equal({ "profile" => narrative, "conclusions" => conclusions, "summary" => summary }, output.fetch("provider_response"))
    assert_equal output.fetch("annotations"), revision.reload.annotations
    assert_equal conclusions.pluck("claim"), output.fetch("annotations").pluck("claim")
    assert_equal conclusions.map { |claim| narrative.index(claim.fetch("anchor")) + claim.fetch("anchor").length },
      output.fetch("annotations").pluck("end_offset")
    assert_equal conclusions.pluck("explanation"), output.fetch("annotations").pluck("explanation")
    assert_equal true, request.dig(:text, :format, :strict)
    assert_equal "json_schema", request.dig(:text, :format, :type)
    assert_equal %w[profile conclusions summary], request.dig(:text, :format, :schema, "properties").keys
    assert_equal %w[profile conclusions summary], request.dig(:text, :format, :schema, "required")

    Ratings::RatingRecording::ReviseRating.call(user_id: @user.id, rating_film_id: rating_film.id, previous_rating_id: rating.id,
      value: Ratings::Rating::Values::BRILLIANT, notes: "I disliked the long wait.")
    assert_no_difference "Ratings::TasteProfileSynthesis.count" do
      error = assert_raises(Ratings::Errors::TasteProfileRefreshFailed) do
        refresh_with_profile_transport(user_id: @user.id, responder:)
      end
      assert_equal :invalid_response, error.reason
    end
    assert_equal revision, current_revision
  end

  test "rejects an annotation whose anchor is ambiguous or missing" do
    add_profile_evidence(@user)
    submit([ "I like quiet dread." ])
    [ "Quiet dread", "Missing claim" ].each do |anchor|
      synthesizer = lambda do |input:, **|
        id = input.fetch("note_changes").find { |change| change.fetch("film_id") == @film.id }.fetch("after_rating_id")
        synthesis("Quiet dread works. Quiet dread unsettles.").merge("conclusions" => [
          { "anchor" => anchor, "claim" => "Enjoys dread.", "explanation" => "The viewer praised quiet dread.", "citations" => [ citation(id, "I like quiet dread.") ] }
        ])
      end
      assert_no_difference "Ratings::TasteProfileRevision.count" do
        error = assert_raises(Ratings::Errors::TasteProfileRefreshFailed) do
          refresh_with_profile_transport(user_id: @user.id, responder: profile_responder(synthesizer))
        end
        assert_equal :invalid_response, error.reason
      end
    end
  end

  test "only exact unambiguous excerpts become character ranges into the original notes" do
    support = add_profile_evidence(@user)
    rating = submit([ "👻 The sound worked. The pacing worked. The ending was too loud." ])
    valid_quotes = [ "The sound worked.", "The ending was too loud." ]
    [ "I liked the sound.", "worked." ].each do |quote|
      synthesizer = lambda do |**|
        synthesis.merge("conclusions" => [
          { "anchor" => "Likes quiet dread.", "claim" => "Likes quiet dread.", "explanation" => "The viewer discussed the sound.",
            "citations" => [ citation(rating.id, quote) ] }
        ])
      end
      error = assert_raises(Ratings::Errors::TasteProfileRefreshFailed) do
        refresh_with_profile_transport(user_id: @user.id, responder: profile_responder(synthesizer))
      end
      assert_equal :invalid_response, error.reason
      assert_nil current_revision
    end

    synthesizer = lambda do |**|
      synthesis.merge("conclusions" => [
        { "anchor" => "Likes quiet dread.", "claim" => "Likes quiet dread.", "explanation" => "The sound worked until the loud ending.",
          "citations" => [ *valid_quotes.map { |quote| citation(rating.id, quote) }, citation(support.id, support.notes) ] }
      ])
    end
    revision = refresh_with_profile_transport(user_id: @user.id, responder: profile_responder(synthesizer))
    evidence = revision.taste_profile_synthesis.output.fetch("evidence").find { |entry| entry.fetch("rating_id") == rating.id }
    assert_equal rating.notes, evidence.fetch("text")
    ranges = revision.annotations.sole.fetch("citations").select { |range| range.fetch("rating_id") == rating.id }
    assert_equal 2, ranges.first.fetch("start_offset")
    assert_equal valid_quotes, ranges.map { |range| evidence.fetch("text")[range.fetch("start_offset")...range.fetch("end_offset")] }
  end

  test "an incomplete OpenAI response leaves the previous profile current" do
    add_profile_evidence(@user)
    rating = submit([ "I liked the quiet dread." ])
    revision = refresh { |**| synthesis }
    revise(rating, [ "The loud shocks worked." ])
    responder = ->(*) { [ 200, { "status" => "incomplete" } ] }

    assert_no_difference "Ratings::TasteProfileSynthesis.count" do
      error = assert_raises(Ratings::Errors::TasteProfileRefreshFailed) do
        refresh_with_profile_transport(user_id: @user.id, responder:)
      end
      assert_equal :invalid_response, error.reason
    end
    assert_equal revision, current_revision
  end

  test "an invalid preview leaves the full profile and preview at their previous revision" do
    add_profile_evidence(@user)
    rating = submit([ "I liked the quiet dread." ])
    revision = refresh { |**| synthesis }
    revise(rating, [ "The loud shocks worked." ])

    result = synthesis("You enjoy loud shocks.")
    invalid_responses = [ result.except("summary"), *[ nil, " ", "Two paragraphs.\n\nNot a preview.", "x" * 501 ].map { |value| result.merge("summary" => value) } ]
    assert_no_difference [ "Ratings::TasteProfileSynthesis.count", "Ratings::TasteProfileRevision.count" ] do
      invalid_responses.each do |response|
        error = assert_raises(Ratings::Errors::TasteProfileRefreshFailed) { refresh { |**| response } }
        assert_equal :invalid_response, error.reason
      end
    end
    assert_equal revision, current_revision
    assert_equal revision.summary, current_revision.summary
  end

  test "synthesis sends the full context for a large rating history" do
    evidence = Array.new(100) do |index|
      { "film_id" => index + 1, "rating_id" => index + 1, "film_title" => "Film #{index}",
        "source_paragraphs" => [ "Source text. " * 2_900 ], "text" => "I liked the atmosphere." }
    end
    assessment = build_assessment(evidence)
    responder = profile_responder(lambda do |input:, **|
      assert_nil input.fetch("previous_profile")
      changes = input.fetch("note_changes")
      assert_equal evidence.pluck("source_paragraphs"), changes.pluck("source_paragraphs")
      assert_equal evidence.pluck("text"), changes.pluck("after")
      synthesis.merge("conclusions" => [
        { "anchor" => "Likes quiet dread.", "claim" => "Enjoys atmosphere.", "explanation" => "The viewer praised atmosphere.",
          "citations" => [ citation(1, "I liked the atmosphere."), citation(2, "I liked the atmosphere.") ] }
      ])
    end)

    run_generation(assessment, responder:)
    assert_equal "Likes quiet dread.", assessment.result.fetch("profile")
  end

  test "an oversized synthesis input is rejected before contacting the provider" do
    limit = Ratings::TasteProfiling::GenerateTasteProfile::CONFIGURATION.fetch("maximum_request_bytes")
    assessment = build_assessment([ { "film_id" => 1, "rating_id" => 1, "film_title" => "Film",
      "source_paragraphs" => [ "x" * limit ], "text" => "I liked the atmosphere." },
      { "film_id" => 2, "rating_id" => 2, "film_title" => "Another", "text" => "The atmosphere worked here too." } ])
    error = assert_raises(Ratings::Errors::TasteProfileRefreshFailed) { run_generation(assessment) }
    assert_equal :input_limit, error.reason
    execution = Foundation::AI::Execution.where(user: @user).sole
    assert_equal "rejected", execution.status
    assert_empty execution.attempts
  end

  test "recording rejects an invalid synthesis snapshot" do
    add_profile_evidence(@user)
    result = { "evidence" => [ { "text" => "Unlinked notes" } ], "profile" => "Profile",
      "synthesis" => synthesis.except("profile"), "trace_id" => nil }
    assessment = Struct.new(:result, :input).new(result, [])
    submit([ "Evidence" ])
    taste_profile = refresh { |**| synthesis }.taste_profile

    assert_no_difference "Ratings::TasteProfileSynthesis.count" do
      error = assert_raises(ActiveRecord::RecordInvalid) do
        Ratings::TasteProfileSynthesis.record!(taste_profile:, generation: assessment)
      end
      assert error.record.errors.of_kind?(:output, :invalid)
    end
  end

  test "a recorded synthesis cannot be applied twice" do
    add_profile_evidence(@user)
    submit([ "Evidence" ])
    revision = refresh { |**| synthesis }
    recorded_synthesis = revision.taste_profile_synthesis

    assert_no_difference "Ratings::TasteProfileRevision.count" do
      error = assert_raises(Ratings::Errors::TasteProfileRefreshFailed) { revision.taste_profile.publish_revision!(synthesis: recorded_synthesis) }
      assert_equal :already_applied, error.reason
    end
    assert_equal revision, current_revision
  end

  test "unchanged or initially empty evidence does not synthesize" do
    assert_nil refresh { flunk "Empty evidence must skip synthesis" }
    assert_nil taste_profile
    rating = submit([])
    assert_nil refresh { flunk "A rating without notes cannot create a profile" }
    assert_nil taste_profile
    revise(rating, [ "The ending was unsettling." ])
    revision = refresh { flunk "One film must not call the model" }
    another_film = Registry::Film.create!(title: "No notes")
    another_rating_film = Ratings::RatingFilm.create!(user: @user, film: another_film)
    another_rating_film.submit_rating!(value: Ratings::Rating::Values::BRILLIANT)

    assert_no_difference [ "Ratings::TasteProfile.count", "Ratings::TasteProfileRevision.count", "Ratings::TasteProfileSynthesis.count" ] do
      assert_no_queries_match(/"taste_profile_syntheses"/) do
        current = refresh { flunk "Unchanged evidence must skip synthesis" }
        assert_equal revision, current
        assert current.insufficient_evidence?
      end
    end
  end

  test "a synthesis policy change rebuilds unchanged evidence without carrying prior conclusions forward" do
    add_profile_evidence(@user)
    submit([ "The ending was unsettling." ])
    generation = Ratings::TasteProfiling::GenerateTasteProfile
    previous = stub_const(generation, :INSTRUCTIONS, "Previous synthesis instructions") do
      refresh { |**| synthesis }
    end

    replacement = refresh do |notes:, **|
      assert_nil notes.fetch("previous_profile")
      assert_equal 2, notes.fetch("note_changes").size
      synthesis("").merge("summary" => "", "conclusions" => [])
    end
    refute_equal previous.id, replacement.id
    assert_equal replacement, current_revision
  end

  test "revising only the rating skips synthesis even though notes IDs change" do
    add_profile_evidence(@user)
    original_rating = submit([ "Quiet dread", "The ending" ])
    revision = refresh { |**| synthesis }
    replacement = revise(original_rating, [ "Quiet dread", "The ending" ])
    assert_not_equal original_rating.id, replacement.id

    assert_equal revision, refresh { flunk "Identical saved texts must skip synthesis" }
    assert_equal revision, taste_profile.revisions.sole
  end

  test "an independent edit remaps a citation to the latest rating with identical notes" do
    support_rating = add_profile_evidence(@user)
    original = submit([ "The long silences made the house feel unsafe." ])
    previous = refresh { |**| synthesis("Enjoys quiet dread.") }
    replacement = revise(original, [ original.notes ])
    film = Registry::Film.create!(title: "Another horror film")
    added = Ratings::RatingFilm.create!(user: @user, film:).submit_rating!(value: "brilliant", notes: "I enjoyed the eerie score.")

    revision = refresh do |notes:, **|
      support = notes.dig("previous_profile", "claims").sole.fetch("supporting_notes").find { |note| note.fetch("previous_rating_id") == original.id }
      assert_equal [ original.id, replacement.id, [ original.notes ] ],
        support.values_at("previous_rating_id", "current_rating_id", "retained_quotes")
      assert_equal [ added.id ], notes.fetch("note_changes").pluck("after_rating_id")
      synthesis("Enjoys quiet dread and eerie music.")
    end

    assert_includes revision.annotations.sole.fetch("citations").pluck("rating_id"), replacement.id
    refute_includes revision.annotations.sole.fetch("citations").pluck("rating_id"), original.id
    assert_equal [ support_rating.id, original.id ], previous.annotations.sole.fetch("citations").pluck("rating_id")
  end

  test "changes that cancel before refresh leave the existing revision current" do
    add_profile_evidence(@user)
    original_rating = submit([ "Quiet dread" ])
    revision = refresh { |**| synthesis }
    changed = revise(original_rating, [ "Quiet dread", "The ending" ])
    revise(changed, [ "Quiet dread" ])

    assert_equal revision, refresh { flunk "Cancelled notes changes must skip synthesis" }
    assert_equal revision, taste_profile.revisions.sole
  end

  test "the same notes attached to a different film changes the synthesis input" do
    add_profile_evidence(@user)
    original_rating = submit([ "The ending worked." ])
    original = refresh { |**| synthesis }
    revise(original_rating, [])
    another_film = Registry::Film.create!(title: "Another portrayal")
    another_rating_film = Ratings::RatingFilm.create!(user: @user, film: another_film)
    another_rating_film.submit_rating!(value: Ratings::Rating::Values::BRILLIANT, notes: "The ending worked.")

    revision = refresh do |notes:, **|
      changes = notes.fetch("note_changes").index_by { |change| change.fetch("film_id") }
      assert_equal [ "The ending worked.", nil ], changes.fetch(@film.id).values_at("before", "after")
      assert_equal [ another_film.title, nil, "The ending worked." ],
        changes.fetch(another_film.id).values_at("film_title", "before", "after")
      synthesis
    end

    assert_equal original.taste_profile_id, revision.taste_profile_id
    assert_equal revision, current_revision
  end

  test "incremental synthesis gets changed film context and maps each prior claim to surviving evidence" do
    changed_film = Registry::Film.new(tmdb_id: 400).import!(tmdb_data: { title: "Changed film", release_date: nil,
      tmdb_metadata: { "details" => {} } }, wikipedia_context: wikipedia_context(tmdb_id: 400, text: "Changed film context."))
    unchanged_film = Registry::Film.new(tmdb_id: 401).import!(tmdb_data: { title: "Unchanged film", release_date: nil,
      tmdb_metadata: { "details" => {} } }, wikipedia_context: wikipedia_context(tmdb_id: 401, wikidata_id: "Q2", text: "Unchanged film context."))
    changed = Ratings::RatingFilm.create!(user: @user, film: changed_film)
    unchanged = Ratings::RatingFilm.create!(user: @user, film: unchanged_film)
    original_rating = changed.submit_rating!(value: "brilliant", notes: "Slow pacing worked.\n\nThe sound built dread.")
    retained = unchanged.submit_rating!(value: "brilliant", notes: "The pace worked for me. Quiet sound built dread.")
    narrative = "Slow pacing works. Sound builds dread."
    responder = profile_responder(lambda do |**|
      synthesis(narrative).merge("conclusions" => [
        { "anchor" => "Slow pacing works.", "claim" => "Likes slow pacing.", "explanation" => "Praised the pace.",
          "citations" => [ citation(original_rating.id, "Slow pacing worked."), citation(retained.id, "The pace worked for me.") ] },
        { "anchor" => "Sound builds dread.", "claim" => "Likes dread through sound.", "explanation" => "Praised the sound.",
          "citations" => [ citation(original_rating.id, "The sound built dread."), citation(retained.id, "Quiet sound built dread.") ] }
      ])
    end)
    original = refresh_with_profile_transport(user_id: @user.id, responder:)

    revised = changed.revise_rating!(previous_rating_id: original_rating.id, value: "brilliant",
      notes: "The slow pace worked for me.\n\nThe sound built dread.\n\nThe gore distracted me.")
    retained_id, added_id = retained.id, revised.id
    synthesizer = lambda do |input:, **|
      assert_equal original.profile, input.dig("previous_profile", "narrative")
      refute_includes JSON.generate(input), original.summary
      claims = input.dig("previous_profile", "claims").index_by { |claim| claim.fetch("claim") }
      pacing, retained_pacing = claims.fetch("Likes slow pacing.").fetch("supporting_notes")
      sound = claims.fetch("Likes dread through sound.").fetch("supporting_notes").first
      assert_equal [ original_rating.id, added_id, [ "Slow pacing worked." ], [] ],
        pacing.values_at("previous_rating_id", "current_rating_id", "quotes", "retained_quotes")
      assert_equal [ added_id, [ "The sound built dread." ] ], sound.values_at("current_rating_id", "retained_quotes")
      assert_equal retained_id, retained_pacing.fetch("current_rating_id")
      change = input.fetch("note_changes").sole
      assert_equal [ original_rating.id, added_id, original_rating.notes, revised.notes ],
        change.values_at("before_rating_id", "after_rating_id", "before", "after")
      assert_equal changed_film.wikipedia_context.fetch("source_paragraphs"), change.fetch("source_paragraphs")
      refute_includes JSON.generate(input), "Unchanged film context."
      synthesis("Slow pacing still works.").merge("conclusions" => [
        { "anchor" => "Slow pacing still works.", "claim" => "Likes slow pacing.", "explanation" => "The revised text still praises the pace.",
          "citations" => [ citation(added_id, "The slow pace worked for me."), citation(retained.id, "The pace worked for me.") ] }
      ])
    end

    revision = refresh_with_profile_transport(user_id: @user.id, responder: profile_responder(synthesizer))

    assert_equal [ added_id, retained_id ], revision.taste_profile_synthesis.output.fetch("annotations").sole.fetch("citations").pluck("rating_id")
    saved_basis = revision.taste_profile_synthesis.output.dig("synthesis", "basis")
    assert_equal original.id, saved_basis.fetch("previous_profile_revision_id")
    assert_equal [ { "before_rating_id" => original_rating.id, "after_rating_id" => added_id } ], saved_basis.fetch("note_changes")
    assert_equal retained_id, saved_basis.fetch("retained_rating_ids").fetch(retained_id.to_s)
  end

  test "a removed notes cannot be cited in an incremental revision" do
    add_profile_evidence(@user)
    original_rating = submit([ "The sound worked.", "The pacing worked." ])
    removed_id = original_rating.id
    original = refresh { |**| synthesis }
    revise(original_rating, [ "The pacing worked." ])
    synthesizer = lambda do |**|
      synthesis("Sound worked.").merge("conclusions" => [
        { "anchor" => "Sound worked.", "claim" => "Likes the sound.", "explanation" => "The old notes praised sound.",
          "citations" => [ citation(removed_id, "The sound worked.") ] }
      ])
    end

    error = assert_raises(Ratings::Errors::TasteProfileRefreshFailed) do
      refresh_with_profile_transport(user_id: @user.id, responder: profile_responder(synthesizer))
    end

    assert_equal :invalid_response, error.reason
    assert_equal original, current_revision
  end

  test "incremental synthesis receives uncited current evidence after earlier support is removed" do
    rating = submit([ "The sound worked." ])
    other_sound = add_profile_evidence(@user, notes: "I liked the way it used sound.")
    pacing = add_profile_evidence(@user, notes: "The pacing worked.")
    other_pacing = add_profile_evidence(@user, notes: "I liked the pacing here too.")
    initial = lambda do |**|
      synthesis("Sound worked.").merge("conclusions" => [
        { "anchor" => "Sound worked.", "claim" => "Likes the sound.", "explanation" => "Both notes praised the sound.",
          "citations" => [ citation(rating.id, rating.notes), citation(other_sound.id, other_sound.notes) ] }
      ])
    end
    refresh_with_profile_transport(user_id: @user.id, responder: profile_responder(initial))
    revise(rating, [])
    other_sound.rating_film.revise_rating!(previous_rating_id: other_sound.id, value: "brilliant", notes: nil)

    revision = refresh do |notes:, **|
      changes = notes.fetch("note_changes").index_by { |change| change.fetch("before_rating_id") }
      assert_equal [ rating.notes, nil ], changes.fetch(rating.id).values_at("before", "after")
      assert_equal [ pacing.notes, pacing.notes, pacing.id ], changes.fetch(pacing.id).values_at("before", "after", "after_rating_id")
      assert_equal [ other_pacing.notes, other_pacing.notes, other_pacing.id ], changes.fetch(other_pacing.id).values_at("before", "after", "after_rating_id")
      synthesis("Pacing worked.")
    end

    assert_equal "Pacing worked.", revision.profile
  end

  test "a completed no-pattern response clears a previous profile and preserves the assessed journal" do
    support = add_profile_evidence(@user)
    rating = submit([ "The quiet dread worked." ])
    previous = refresh { |**| synthesis }
    revised = revise(rating, [ "The quiet parts dragged." ])
    revision = refresh { |**| synthesis("").merge("summary" => "") }

    assert_equal revision, current_revision
    assert revision.insufficient_evidence?
    assert_empty revision.profile
    assert_empty revision.summary
    assert_empty revision.annotations
    assert_equal [ support.id, revised.id ], revision.taste_profile_synthesis.output.fetch("evidence").pluck("rating_id")
    assert_equal "2", revision.taste_profile_synthesis.output.dig("synthesis", "prompt", "version")
    assert_equal "Likes quiet dread.", previous.reload.profile
    assert_equal revision.id, Ratings::RatingQualityReassessmentRequest.find_by!(user: @user).taste_profile_revision_id
  end

  test "different citations to the same film cannot establish a recurring pattern" do
    rating = submit([ "The sound worked. The quiet made me wait for trouble." ])
    add_profile_evidence(@user)
    synthesizer = lambda do |**|
      synthesis.merge("conclusions" => [ { "anchor" => "Likes quiet dread.", "claim" => "Likes quiet dread.", "explanation" => "The notes praised both cues.",
        "citations" => [ citation(rating.id, "The sound worked."), citation(rating.id, "The quiet made me wait for trouble.") ] } ])
    end

    error = assert_raises(Ratings::Errors::TasteProfileRefreshFailed) do
      refresh_with_profile_transport(user_id: @user.id, responder: profile_responder(synthesizer))
    end
    assert_equal :invalid_response, error.reason
    assert_nil current_revision
  end

  test "removing the last notes records a cleared revision without synthesis" do
    support = add_profile_evidence(@user)
    rating = submit([ "The ending was unsettling." ])
    original = refresh { |**| synthesis }
    revise(rating, [])

    support.rating_film.revise_rating!(previous_rating_id: support.id, value: "brilliant", notes: nil)
    cleared = refresh { flunk "Removed evidence must not trigger synthesis" }

    assert_equal cleared, current_revision
    assert_empty cleared.taste_profile_synthesis.output.fetch("evidence")
    assert_empty cleared.profile
    assert_nil cleared.taste_profile_synthesis.output.fetch("synthesis")
    assert_equal "Likes quiet dread.", original.reload.profile
    assert_equal cleared, refresh { flunk "Unchanged empty evidence must skip synthesis" }
  end

  test "identical profile text records newly examined evidence and skips a repeat call" do
    support = add_profile_evidence(@user)
    rating = submit([ "The quiet dread worked." ])
    original = refresh { |**| synthesis }
    replacement = revise(rating, [ "The quiet dread was effective." ])

    revision = refresh { |**| synthesis("  Likes quiet dread.  ") }

    assert_not_equal original.id, revision.id
    assert_equal original.taste_profile, revision.taste_profile
    assert_equal [ original, revision ], taste_profile.revisions.order(:id).to_a
    assert_equal original.profile, revision.profile
    assert_equal [ support.id, replacement.id ], revision.taste_profile_synthesis.output.fetch("evidence").pluck("rating_id")
    assert_equal revision, refresh { flunk "The changed evidence has already been examined" }
  end

  test "provider and response failures preserve the current revision" do
    add_profile_evidence(@user)
    rating = submit([ "Old evidence" ])
    original = refresh { |**| synthesis }
    revise(rating, [ "New evidence" ])

    assert_no_difference [ "Ratings::TasteProfile.count", "Ratings::TasteProfileRevision.count", "Ratings::TasteProfileSynthesis.count" ] do
      error = assert_raises(Ratings::Errors::TasteProfileRefreshFailed) do
        refresh { |**| raise Timeout::Error, "private provider failure" }
      end
      assert_equal :provider_failure, error.reason
      assert_nil error.cause
      refute_includes error.message, "private provider failure"

      error = assert_raises(Ratings::Errors::TasteProfileRefreshFailed) do
        refresh { |**| synthesis.merge("usage" => { "input" => -1, "output" => 4 }) }
      end
      assert_equal :invalid_response, error.reason
    end
    assert_equal original, current_revision
  end

  test "failure applying the first revision leaves no parent or synthesis" do
    add_profile_evidence(@user)
    submit([ "Evidence" ])
    failure = -> { raise ActiveRecord::StatementInvalid, "injected revision persistence failure" }
    Ratings::TasteProfileRevision.set_callback(:create, :after, failure)

    assert_no_difference [ "Ratings::TasteProfile.count", "Ratings::TasteProfileRevision.count", "Ratings::TasteProfileSynthesis.count" ] do
      assert_raises(ActiveRecord::StatementInvalid) { refresh { |**| synthesis } }
    end
  ensure
    Ratings::TasteProfileRevision.skip_callback(:create, :after, failure, raise: false) if failure.present?
  end

  test "persistence failure rolls back the replacement revision" do
    add_profile_evidence(@user)
    rating = submit([ "Old evidence" ])
    original = refresh { |**| synthesis }
    revise(rating, [ "New evidence" ])
    failure = -> { raise ActiveRecord::StatementInvalid, "injected profile persistence failure" }
    Ratings::TasteProfileRevision.set_callback(:create, :after, failure)

    assert_no_difference [ "Ratings::TasteProfile.count", "Ratings::TasteProfileRevision.count", "Ratings::TasteProfileSynthesis.count" ] do
      assert_raises(ActiveRecord::StatementInvalid) { refresh { |**| synthesis("New profile") } }
    end
    assert_equal original, current_revision
  ensure
    Ratings::TasteProfileRevision.skip_callback(:create, :after, failure, raise: false) if failure.present?
  end

  test "expired guest cleanup removes private profile revisions" do
    add_profile_evidence(@user)
    submit([ "Guest evidence" ])
    revision = refresh { |**| synthesis }

    travel Identity::UserGuest::EXPIRY_DURATION + 1.second do
      assert_equal 1, Identity::AccountAdministration::CleanupExpiredAccounts.call.fetch(:guests_deleted)
    end

    assert_not Ratings::TasteProfile.exists?(revision.taste_profile_id)
    assert_not Ratings::TasteProfileRevision.exists?(revision.id)
    assert_not Ratings::TasteProfileSynthesis.exists?(revision.taste_profile_synthesis_id)
  end

  test "a rating revised during synthesis invalidates the result" do
    add_profile_evidence(@user)
    rating = submit([ "Old evidence" ])

    assert_no_difference [ "Ratings::TasteProfile.count", "Ratings::TasteProfileRevision.count", "Ratings::TasteProfileSynthesis.count" ] do
      error = assert_raises(Ratings::Errors::TasteProfileRefreshFailed) do
        refresh do |**|
          revise(rating, [ "New evidence" ])
          synthesis
        end
      end
      assert_equal :stale_inputs, error.reason
    end
  end

  test "an identical revision during synthesis preserves the assessed ID without pending changes" do
    support = add_profile_evidence(@user)
    rating = submit([ "Quiet dread worked." ])
    revision = refresh do |**|
      revise(rating, [ rating.notes ])
      synthesis
    end

    assert_equal [ support.id, rating.id ], revision.annotations.sole.fetch("citations").pluck("rating_id")
    assert_equal [ support.id, rating.id ], revision.taste_profile_synthesis.output.fetch("evidence").pluck("rating_id")
    assert_empty Ratings::TasteProfiling::ViewTasteProfile.call(user_id: @user.id).fetch(:changes)
    assert_equal revision, refresh { flunk "Identical notes must not trigger another synthesis" }
  end

  test "a competing completion wins and the older result cannot replace it" do
    add_profile_evidence(@user)
    submit([ "Evidence" ])
    winner = nil
    original_tracer = ActivityMonitoring.operation_tracer
    exporter = OpenTelemetry::SDK::Trace::Export::InMemorySpanExporter.new
    provider = OpenTelemetry::SDK::Trace::TracerProvider.new
    provider.add_span_processor(OpenTelemetry::SDK::Trace::Export::SimpleSpanProcessor.new(exporter))
    ActivityMonitoring.operation_tracer = provider.tracer(ActivityMonitoring::Scopes::OPERATIONS)

    error = assert_raises(Ratings::Errors::TasteProfileRefreshFailed) do
      refresh do |**|
        winner = refresh { |**| synthesis("Competing profile") }
        synthesis("Older result")
      end
    end

    assert_equal :stale_inputs, error.reason
    assert_equal winner.taste_profile, Ratings::TasteProfile.sole
    assert_equal winner, Ratings::TasteProfileRevision.sole
    assert_equal "Competing profile", winner.profile
    assert_equal winner.taste_profile_synthesis, Ratings::TasteProfileSynthesis.sole
    superseded = exporter.finished_spans.select { |span| span.attributes["outcome"] == "superseded" }.sole
    assert_equal "refresh taste profile", superseded.name
    assert_equal OpenTelemetry::Trace::Status::UNSET, superseded.status.code
    assert_equal [ "succeeded", "succeeded" ], Foundation::AI::Execution.where(user: @user).pluck(:status)
  ensure
    ActivityMonitoring.operation_tracer = original_tracer
    provider&.shutdown
  end

  test "an inactive viewer cannot synthesize or record a profile" do
    submit([ "Guest evidence" ])
    travel Identity::UserGuest::EXPIRY_DURATION + 1.second do
      assert_no_difference [ "Ratings::TasteProfile.count", "Ratings::TasteProfileRevision.count", "Ratings::TasteProfileSynthesis.count" ] do
        assert_raises(Identity::Errors::Unavailable) { refresh { flunk "Inactive viewer must skip synthesis" } }
      end
    end
  end

  test "exported spans contain usage and revision linkage without private evidence or result text" do
    add_profile_evidence(@user)
    submit([ "private original notes" ])
    exporter = OpenTelemetry::SDK::Trace::Export::InMemorySpanExporter.new
    provider = OpenTelemetry::SDK::Trace::TracerProvider.new
    provider.add_span_processor(OpenTelemetry::SDK::Trace::Export::SimpleSpanProcessor.new(exporter))

    original_provider = OpenTelemetry.tracer_provider
    original_tracer = ActivityMonitoring.operation_tracer
    OpenTelemetry.tracer_provider = provider
    ActivityMonitoring.operation_tracer = provider.tracer(ActivityMonitoring::Scopes::OPERATIONS)
    responder = lambda do |http, *|
      evidence = JSON.parse(JSON.parse(http.body).fetch("input"))
      profile = "private synthesized profile"
      result = synthesis(profile).merge("conclusions" => [
        { "anchor" => profile, "claim" => profile, "explanation" => profile, "citations" => profile_citations(evidence) }
      ])
      [ 200, profile_response(result).merge("provider_detail" => "private-provider-detail") ]
    end
    revision = refresh_with_profile_transport(user_id: @user.id, responder:)

    spans = exporter.finished_spans.index_by(&:name)
    root = spans.fetch("refresh taste profile")
    generation = spans.values.find { |span| span.attributes[ActivityMonitoring::Attributes::AI_EXECUTION_ID].present? }
    execution = Foundation::AI::Execution.where(user: @user).sole
    assert_equal revision.id, root.attributes.fetch(ActivityMonitoring::Attributes::PROFILE_REVISION_ID)
    assert_equal revision.taste_profile_synthesis_id, root.attributes.fetch("taste_profile_synthesis.id")
    assert_equal root.trace_id.unpack1("H*"), revision.taste_profile_synthesis.output.fetch("trace_id")
    assert_equal root.trace_id, generation.trace_id
    assert_equal execution.id, generation.attributes.fetch(ActivityMonitoring::Attributes::AI_EXECUTION_ID)
    assert_equal execution.business_operation_id, revision.taste_profile_synthesis.output.fetch("business_operation_id")
    assert_equal [ 12, 4 ], execution.attempts.sole.values_at(:input_tokens, :output_tokens)
    attributes = spans.values.map(&:attributes).to_json
    refute_includes attributes, "private original notes"
    refute_includes attributes, "private synthesized profile"
    refute_includes attributes, "synthetic-profile-key"
    refute_includes attributes, "private-provider-detail"
    refute_includes attributes, Ratings::TasteProfiling::GenerateTasteProfile::INSTRUCTIONS
    refute_includes revision.taste_profile_synthesis.inspect, "private original notes"
    refute_includes revision.taste_profile_synthesis.inspect, "private synthesized profile"
    refute_includes revision.inspect, "private synthesized profile"
    refute_includes revision.inspect, "private original notes"
    %w[input output profile annotations notes].each do |attribute|
      assert_equal "[FILTERED]", ActiveRecord::Base.inspection_filter.filter_param(attribute, "private stored data")
    end
  ensure
    ActivityMonitoring.operation_tracer = original_tracer
    OpenTelemetry.tracer_provider = original_provider if original_provider
    provider&.shutdown
  end

  private

  def build_assessment(evidence)
    Ratings::TasteProfiling::GenerateTasteProfile.new(evidence:, previous_profile_basis: nil)
  end

  def run_generation(assessment, responder: nil)
    with_profile_transport(responder) do
      assessment.call(user: @user, business_operation_id: SecureRandom.uuid,
        context: Ratings::TasteProfiling::TasteProfileSpecialist.context)
    end
  end

  def taste_profile
    Ratings::TasteProfile.find_by(user: @user)
  end

  def current_revision
    taste_profile&.current_revision
  end

  def submit(notes)
    Ratings::RatingRecording::SubmitRating.call(user_id: @user.id, rating_film_id: @rating_film.id,
      value: Ratings::Rating::Values::PRETTY_GOOD, notes: notes.join("\n\n").presence)
  end

  def revise(rating, notes)
    Ratings::RatingRecording::ReviseRating.call(user_id: @user.id, rating_film_id: @rating_film.id,
      previous_rating_id: rating.id, value: Ratings::Rating::Values::BRILLIANT, notes: notes.join("\n\n").presence)
  end

  def refresh(&synthesizer)
    adapter = lambda do |input:, **options|
      response = synthesizer.call(notes: input, **options)
      profile = response.fetch("profile").strip
      conclusions = profile.empty? ? [] : [
        { "anchor" => profile, "claim" => profile, "explanation" => "The viewer described this reaction.",
          "citations" => profile_citations(input) }
      ]
      response.merge("profile" => profile, "conclusions" => conclusions)
    end
    refresh_with_profile_transport(user_id: @user.id, responder: profile_responder(adapter))
  end

  def citation(rating_id, quote)
    { "rating_id" => rating_id, "quote" => quote }
  end

  def synthesis(profile = "Likes quiet dread.")
    { "profile" => profile, "summary" => "You like the tension to build.", "provider" => "stub", "model" => "stub-model",
      "usage" => { "input" => 12, "output" => 4 } }
  end
end
