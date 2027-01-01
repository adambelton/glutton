module Ratings
  module TasteProfiling
    class RefreshTasteProfile
      class ObtainTasteProfileInference
        MAXIMUM_REQUEST_BYTES = 4_000_000

        def self.current_policy?(inference)
          inference.present? && inference.inference_policy_version == TasteProfileSpecialist::VERSION &&
            inference.model == TasteProfileSpecialist.model.fetch(:model)
        end

        def initialize(user_id:, evidence:, revision:)
          @user_id, @evidence, @revision = user_id, evidence, revision
          @version = TasteProfileSpecialist::VERSION
          @model = TasteProfileSpecialist.model.fetch(:model)
        end

        def call(business_operation_id:, context:)
          profile = TasteProfile.find_by(user_id: @user_id)
          existing = compatible(profile)
          return existing if existing.present?

          unless @evidence.valid_references?(user_id: @user_id) &&
              (@revision.nil? || @revision.taste_profile_id == profile&.id)
            raise Errors::TasteProfileRefreshFailed.new(reason: :stale_inputs)
          end

          prepare_request
          result, provenance = request_synthesis(context:)
          provenance["business_operation_id"] = business_operation_id
          provenance["trace_id"] = ActivityMonitoring.operation_correlation_id
          provenance["basis"] = recorded_synthesis_basis if @previous_profile_basis.present?

          TasteProfile.with_active_owner(@user_id) do |user, profile|
            profile ||= TasteProfile.create!(user:)
            winner = compatible(profile)
            next winner if winner.present?

            basis = profile.revisions.find(@previous_profile_basis.fetch(:revision_id)) if @previous_profile_basis.present?
            profile.inferences.create!(basis_revision: basis, evidence: @evidence.notes,
              model: @model, inference_policy_version: @version, result:, provenance:)
          end
        end

        private

        def compatible(profile)
          return unless profile.present?

          candidates = profile.inferences.where(inference_policy_version: @version, model: @model)
          preferred = profile.current_revision&.taste_profile_synthesis&.taste_profile_inference_id
          if preferred.present?
            published = candidates.find_by(id: preferred)
            return published if published.present? && @evidence.equivalent?(published.evidence)
          end

          # Source snapshots can be large. Scan older compatible work in stable ID order.
          candidates.where.not(id: preferred).find_each(batch_size: 5).detect { |candidate| @evidence.equivalent?(candidate.evidence) }
        end

        def prepare_request
          previous = @revision&.taste_profile_synthesis
          if @revision&.profile.present? && self.class.current_policy?(previous&.taste_profile_inference)
            @previous_profile_basis = { revision_id: @revision.id, profile: @revision.profile,
              evidence: previous.evidence, annotations: @revision.annotations }
          end
          @changes = @evidence.comparison(@previous_profile_basis&.fetch(:evidence) || [])
          @prior_claims = @previous_profile_basis.present? ? prior_claims : []
          @note_changes = @changes.changes.map { |before, after| note_change(before, after) }
          cited = @prior_claims.flat_map { |claim| claim.fetch("supporting_notes").pluck("current_rating_id") }.to_set
          @changes.retained.each_value do |note|
            @note_changes << note_change(note, note) unless cited.include?(note.fetch("rating_id"))
          end
        end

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
            "retained_quotes" => quotes.select { |quote| current_note.present? && JournalEvidence.unique_quote_start(current_note.fetch("text"), quote) }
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
            "note_changes" => @note_changes.map { |change| change.slice("before_rating_id", "after_rating_id") },
            "retained_rating_ids" => @changes.retained.transform_values { |note| note.fetch("rating_id") }
          }
        end

        def request_synthesis(context:)
          chat = TasteProfileSpecialist.chat(request_context: context).ask_later(JSON.generate(synthesis_input))
          if JSON.generate(chat.render).bytesize > MAXIMUM_REQUEST_BYTES
            raise Errors::TasteProfileRefreshFailed.new(reason: :input_limit)
          end

          response = chat.generate
          result, usage = TasteProfileSpecialist.parse_result(response)
          provenance = { "provider" => response.provider, "model" => response.model, "usage" => usage,
            "estimated_cost_usd" => TasteProfileSpecialist.estimated_cost(response),
            "settings" => { "effort" => chat.thinking&.fetch(:effort, nil)&.to_s,
              "max_output_tokens" => chat.max_output_tokens, "maximum_request_bytes" => MAXIMUM_REQUEST_BYTES } }
          [ result, provenance ]
        rescue RubyLLM::ConfigurationError, RubyLLM::ModelNotFoundError
          raise Errors::TasteProfileRefreshFailed.new(reason: :provider_failure), cause: nil
        rescue RubyLLM::Error => error
          reason = error.response&.status&.between?(200, 299) ? :invalid_response : :provider_failure
          raise Errors::TasteProfileRefreshFailed.new(reason:), cause: nil
        end
      end
    end
  end
end
