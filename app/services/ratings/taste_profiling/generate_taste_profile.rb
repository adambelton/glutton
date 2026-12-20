module Ratings
  module TasteProfiling
    class GenerateTasteProfile
      CONFIGURATION = TasteProfileSpecialist::CONFIGURATION
      VERSIONS = %w[1 2].freeze
      CURRENT_VERSION = VERSIONS.last
      INSTRUCTIONS = File.read(File.join(__dir__, "taste_profile_prompt_v#{CURRENT_VERSION}.txt")).freeze
      SCHEMA = JSON.parse(File.read(File.join(__dir__, "taste_profile_schema_v#{CURRENT_VERSION}.json"))).freeze

      MAXIMUM_PROFILE_LENGTH = 6_000
      MAXIMUM_SUMMARY_LENGTH = 500

      attr_reader :input, :result

      def self.prompt
        { "version" => CURRENT_VERSION, "instructions" => INSTRUCTIONS,
          "sha256" => Digest::SHA256.hexdigest(INSTRUCTIONS), "schema" => SCHEMA }
      end

      def initialize(evidence:, previous_profile_basis:)
        @evidence = evidence
        @notes_by_rating = evidence.index_by { |note| note.fetch("rating_id") }
        @previous_profile_basis = previous_profile_basis
        @input = []
        @changes = NoteComparison.new(previous_notes: previous_profile_basis&.fetch(:evidence) || [], current_notes: evidence)
        @prior_claims = previous_profile_basis.present? ? prior_claims : []
        @note_changes = @changes.changes.map { |before, after| note_change(before, after) }
        citable_ids = citable_rating_ids
        @note_changes += @changes.retained.values.reject { |note| citable_ids.include?(note.fetch("rating_id")) }
          .map { |note| note_change(note, note) }
      end

      def call(user:, business_operation_id:, context:)
        has_enough_films = @evidence.pluck("film_id").uniq.size >= TasteProfile::MINIMUM_SUPPORTING_FILMS
        profile, annotations, summary, synthesis = if has_enough_films
          response = request_synthesis(user:, business_operation_id:, context:)
          validated_synthesis(response)
        else
          [ "", [], "", nil ]
        end
        @result = { "evidence" => @evidence, "profile" => profile, "summary" => summary,
          "annotations" => annotations, "synthesis" => synthesis, "trace_id" => ActivityMonitoring.current_trace&.trace_id,
          "provider_response" => @provider_response }
        @result["business_operation_id"] = business_operation_id if synthesis.present?
        self
      end

      private

      def synthesis_input
        previous_profile = { "narrative" => @previous_profile_basis.fetch(:profile), "claims" => @prior_claims } if @previous_profile_basis.present?
        { "previous_profile" => previous_profile, "note_changes" => @note_changes }
      end

      def prior_claims
        evidence = @previous_profile_basis.fetch(:evidence).index_by { |note| note.fetch("rating_id") }
        @previous_profile_basis.fetch(:annotations).map do |annotation|
          supporting_notes = annotation.fetch("citations").group_by { |citation| citation.fetch("rating_id") }.map do |id, citations|
            prior_support(evidence.fetch(id), citations)
          end
          annotation.slice("claim", "explanation").merge("supporting_notes" => supporting_notes)
        end
      end

      def prior_support(previous_note, citations)
        id = previous_note.fetch("rating_id")
        current_note = @changes.current_notes_by_film[previous_note.fetch("film_id")]
        quotes = citations.map do |citation|
          previous_note.fetch("text")[citation.fetch("start_offset")...citation.fetch("end_offset")]
        end
        support = {
          "film_title" => previous_note.fetch("film_title"), "previous_rating_id" => id,
          "current_rating_id" => current_note&.fetch("rating_id"), "quotes" => quotes,
          "retained_quotes" => quotes.select { |quote| current_note.present? && unique_quote_start(current_note.fetch("text"), quote) }
        }
        support["text"] = previous_note.fetch("text") if @changes.retained.key?(id)
        support
      end

      def note_change(before, after)
        film = after || before
        change = {
          "film_id" => film.fetch("film_id"), "film_title" => film.fetch("film_title"),
          "source_paragraphs" => film.fetch("source_paragraphs", []),
          "before" => before&.fetch("text"), "after" => after&.fetch("text"),
          "before_rating_id" => before&.fetch("rating_id"), "after_rating_id" => after&.fetch("rating_id")
        }
        if before && after && before["source_paragraphs"] != after["source_paragraphs"]
          change["before_source_paragraphs"] = before.fetch("source_paragraphs", [])
        end
        change
      end

      def recorded_synthesis_basis
        {
          "previous_profile_revision_id" => @previous_profile_basis.fetch(:revision_id),
          "note_changes" => @note_changes.map { |change| change.slice("before_rating_id", "after_rating_id") },
          "retained_rating_ids" => @changes.retained.transform_values { |note| note.fetch("rating_id") }
        }
      end

      def citable_rating_ids
        prior_ids = @prior_claims.flat_map { |claim| claim.fetch("supporting_notes").pluck("current_rating_id") }
        (@note_changes.pluck("after_rating_id") + prior_ids).compact.to_set
      end

      def request_synthesis(user:, business_operation_id:, context:)
        evidence = JSON.generate(synthesis_input)
        bytes = evidence.bytesize + INSTRUCTIONS.bytesize + JSON.generate(SCHEMA).bytesize
        over_limit = bytes > CONFIGURATION.fetch("maximum_request_bytes")
        execution = Foundation::AI::ExecutionContext.new(user:, business_operation_id:, specialist: TasteProfileSpecialist,
          specialist_operation: TasteProfileSpecialist::OPERATION, configuration_version: TasteProfileSpecialist::CONFIGURATION_VERSION,
          instruction_version: CURRENT_VERSION, schema_version: CURRENT_VERSION)
        request = Foundation::AI::OpenAIResponsesRequest.new(schema: SCHEMA)
        response = execution.run(preflight: -> { raise ArgumentError, "Profile synthesis input limit" if over_limit }) do
          specialist = TasteProfileSpecialist.new(context:).with_instructions(INSTRUCTIONS)
            .with_schema(name: "taste_profile", schema: SCHEMA, strict: true)
            .with_provider_options(truncation: :disabled, store: false)
          specialist.before_request do |payload|
            payload[:input] = evidence
            payload.delete(:stream)
            payload.delete(:include)
            @input << { "phase" => "synthesize-taste-profile", "request" => payload }
          end
          specialist.ask_later(evidence)
          request.run { specialist.generate }
        end

        raw = response.raw
        @provider_response = request.result
        @provider_response.merge("provider" => "openai", "model" => raw.body.fetch("model"),
          "usage" => { "input" => raw.body.dig("usage", "input_tokens"), "output" => raw.body.dig("usage", "output_tokens") },
          "settings" => CONFIGURATION.except("model").merge("requested_model" => CONFIGURATION.fetch("model")))
      rescue Foundation::Errors::InvocationFailed => error
        reason = if over_limit
          :input_limit
        elsif error.message == "invalid_response"
          :invalid_response
        else
          :provider_failure
        end
        raise Errors::TasteProfileRefreshFailed.new(reason:), cause: nil
      end

      def validated_synthesis(result)
        profile, conclusions, summary, provider, model, usage = result.values_at("profile", "conclusions", "summary", "provider", "model", "usage")
        if profile == "" && conclusions == [] && summary == ""
          annotations = []
        else
          invalid_response unless profile.is_a?(String) && profile.present? && profile.length <= MAXIMUM_PROFILE_LENGTH

          annotations = validated_conclusions(profile, conclusions)
          summary = validated_summary(summary)
        end
        provenance = result.slice("settings").merge("prompt" => self.class.prompt)
        provenance["basis"] = recorded_synthesis_basis if @previous_profile_basis.present?
        [ profile, annotations, summary, provenance.merge("provider" => provider, "model" => model, "usage" => usage.slice("input", "output")) ]
      rescue Errors::TasteProfileRefreshFailed
        ActivityMonitoring.current_operation_span&.set_outcome(ActivityMonitoring::Outcomes::REJECTED)
        raise
      end

      def validated_summary(summary)
        invalid_response unless summary.is_a?(String)

        summary = summary.strip
        invalid_response unless summary.present? && summary.length <= MAXIMUM_SUMMARY_LENGTH && !summary.match?(/\R/)
        summary
      end

      def validated_conclusions(profile, conclusions)
        invalid_response unless conclusions.is_a?(Array) && conclusions.any?

        evidence_ids = citable_rating_ids
        previous_end = 0
        conclusions.map do |conclusion|
          invalid_response unless conclusion.is_a?(Hash)
          anchor, claim, explanation, citations = conclusion.values_at("anchor", "claim", "explanation", "citations")
          unless [ anchor, claim, explanation ].all? { |text| text.is_a?(String) && text.present? } &&
              citations.is_a?(Array) && citations.any?
            invalid_response
          end

          start = profile.index(anchor)
          invalid_response unless start && start >= previous_end && profile.index(anchor, start + 1).nil?

          previous_end = start + anchor.length
          validated_citations = citations.map { |citation| validated_citation(citation, evidence_ids) }.uniq
          film_ids = validated_citations.map { |citation| @notes_by_rating.fetch(citation.fetch("rating_id")).fetch("film_id") }
          invalid_response if film_ids.uniq.size < TasteProfile::MINIMUM_SUPPORTING_FILMS

          { "claim" => claim.strip, "end_offset" => previous_end, "explanation" => explanation.strip,
            "citations" => validated_citations }
        end
      end

      def validated_citation(citation, evidence_ids)
        invalid_response unless citation.is_a?(Hash)

        rating_id, quote = citation.values_at("rating_id", "quote")
        invalid_response unless rating_id.is_a?(Integer) && evidence_ids.include?(rating_id) &&
          quote.is_a?(String) && quote.present?

        text = @notes_by_rating.fetch(rating_id).fetch("text")
        start = unique_quote_start(text, quote)
        invalid_response unless start

        { "rating_id" => rating_id, "start_offset" => start, "end_offset" => start + quote.length }
      end

      def unique_quote_start(text, quote)
        start = text.index(quote)
        start if start && text.index(quote, start + 1).nil?
      end

      def invalid_response
        raise Errors::TasteProfileRefreshFailed.new(reason: :invalid_response)
      end
    end
  end
end
