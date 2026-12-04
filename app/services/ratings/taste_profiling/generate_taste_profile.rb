module Ratings
  module TasteProfiling
    class GenerateTasteProfile
      CONFIGURATION = JSON.parse(Rails.root.join("config/taste_profile_synthesis.json").read).freeze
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

      def initialize(evidence:, previous_profile_basis:, trace_id:, tracer:, trace_tags:)
        @evidence, @trace_id, @tracer, @trace_tags = evidence, trace_id, tracer, trace_tags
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

      def call(client:)
        has_enough_films = @evidence.pluck("film_id").uniq.size >= TasteProfile::MINIMUM_SUPPORTING_FILMS
        profile, annotations, summary, synthesis = has_enough_films ? synthesize(client) : [ "", [], "", nil ]
        @result = { "evidence" => @evidence, "profile" => profile, "summary" => summary,
          "annotations" => annotations, "synthesis" => synthesis, "trace_id" => @trace_id,
          "provider_response" => @provider_response }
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

      def synthesize(client)
        ActivityMonitoring.trace_ai_generation("synthesize-taste-profile", tracer: @tracer, tags: @trace_tags) do |span|
          profile, annotations, summary, synthesis = validated_synthesis(request_synthesis(client))
          span.set_model(synthesis.fetch("model"))
          span.set_usage(synthesis.fetch("usage"))
          [ profile, annotations, summary, synthesis ]
        end
      end

      def request_synthesis(client)
        request = openai_request
        response = request_completion(client, request)
        invalid_response unless response.status.to_s == "completed"

        parts = response.output.select { |item| item.type.to_s == "message" }.flat_map(&:content)
        invalid_response unless parts.all? { |part| part.type.to_s == "output_text" }

        result = JSON.parse(parts.map(&:text).join("\n"))
        invalid_response unless result.is_a?(Hash)

        @input << { "phase" => "synthesize-taste-profile", "request" => request }
        @provider_response = result
        result.slice("profile", "conclusions", "summary").merge(
          "provider" => "openai", "model" => response.model,
          "usage" => { "input" => response.usage&.input_tokens, "output" => response.usage&.output_tokens },
          "settings" => CONFIGURATION.except("model").merge("requested_model" => CONFIGURATION.fetch("model")))
      rescue JSON::ParserError
        invalid_response
      end

      def openai_request
        input = JSON.generate(synthesis_input)
        if input.bytesize + INSTRUCTIONS.bytesize + JSON.generate(SCHEMA).bytesize > CONFIGURATION.fetch("maximum_request_bytes")
          raise Errors::TasteProfileRefreshFailed.new(reason: :input_limit)
        end

        { model: CONFIGURATION.fetch("model"), instructions: INSTRUCTIONS, input:,
          reasoning: { effort: CONFIGURATION.fetch("effort") }, max_output_tokens: CONFIGURATION.fetch("max_output_tokens"),
          store: false, truncation: :disabled, text: { format: { type: "json_schema", name: "taste_profile", schema: SCHEMA, strict: true } } }
      end

      def request_completion(client, request)
        raise Errors::TasteProfileRefreshFailed.new(reason: :provider_failure) unless client.present?

        client.responses.create(**request)
      rescue StandardError
        raise Errors::TasteProfileRefreshFailed.new(reason: :provider_failure), cause: nil
      end

      def validated_synthesis(result)
        raise Errors::TasteProfileRefreshFailed.new(reason: :invalid_response) unless result.is_a?(Hash)

        profile, conclusions, summary, provider, model, usage = result.values_at("profile", "conclusions", "summary", "provider", "model", "usage")
        unless [ provider, model ].all? { |text| text.is_a?(String) && text.present? } &&
            usage.is_a?(Hash) && usage.values_at("input", "output").all? { |count| count.is_a?(Integer) && count >= 0 }
          raise Errors::TasteProfileRefreshFailed.new(reason: :invalid_response)
        end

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
