module Ratings
  module TasteProfiling
    class RefreshTasteProfile
      class ObtainTasteProfileInference
        MAXIMUM_REQUEST_BYTES = 4_000_000

        def self.current_policy?(inference)
          inference.present? && inference.inference_policy_version == TasteProfileSpecialist::VERSION &&
            inference.model == TasteProfileSpecialist.model.fetch(:model)
        end

        def initialize(user_id:, evidence:)
          @user_id, @evidence = user_id, evidence
          @version = TasteProfileSpecialist::VERSION
          @model = TasteProfileSpecialist.model.fetch(:model)
        end

        def call(business_operation_id:, context:)
          unless @evidence.sufficient? && @evidence.valid_references?(user_id: @user_id)
            raise Errors::TasteProfileRefreshFailed.new(reason: :stale_inputs)
          end

          profile = TasteProfile.find_by(user_id: @user_id)
          existing = compatible(profile)
          return existing if existing.present?

          @basis = incremental_basis(profile)
          prepare_request
          result, provenance = request_inference(context:)
          # PostgreSQL JSONB cannot represent U+0000, even in escaped JSON.
          if contains_null_character?(result) || contains_null_character?(provenance)
            raise Errors::TasteProfileRefreshFailed.new(reason: :unstorable_response), cause: nil
          end
          validate_result!(result)
          provenance["business_operation_id"] = business_operation_id
          provenance["trace_id"] = ActivityMonitoring.operation_correlation_id
          provenance["basis"] = recorded_changes if @basis.present?

          TasteProfile.with_active_owner(@user_id) do |user, profile|
            profile ||= TasteProfile.create!(user:)
            winner = compatible(profile)
            next winner if winner.present?

            profile.inferences.create!(basis_inference: @basis, evidence: @evidence.notes,
              model: @model, inference_policy_version: @version, result:, provenance:)
          end
        end

        private

        def candidates(profile)
          profile.inferences.where(inference_policy_version: @version, model: @model)
        end

        def compatible(profile)
          return unless profile.present?

          candidates(profile).find_each(batch_size: 5).detect { |candidate| @evidence.equivalent?(candidate.evidence) }
        end

        def incremental_basis(profile)
          return unless profile.present?

          # Rank by useful evidence, independently of completion or publication order.
          removals = @evidence.last_removals(user_id: @user_id)
          best = candidates(profile).find_each(batch_size: 5).max_by do |candidate|
            shared = @evidence.continuous_films(candidate.evidence, removals)
            same_text = @evidence.comparison(shared).retained.size
            [ shared.size, same_text, -candidate.evidence.size, candidate.id ]
          end
          return unless best.present? && best.result.fetch("profile").present?
          return if @evidence.continuous_films(best.evidence, removals).size < TasteProfileSpecialist::MINIMUM_SUPPORTING_FILMS

          best
        end

        def prepare_request
          @changes = @evidence.comparison(@basis&.evidence || [])
          @prior_claims = @basis.present? ? prior_claims : []
          @note_changes = @changes.changes.map { |before, after| note_change(before, after) }
          cited = @prior_claims.flat_map { |claim| claim.fetch("supporting_notes").pluck("current_rating_id") }.to_set
          @changes.retained.each_value do |note|
            @note_changes << note_change(note, note) unless cited.include?(note.fetch("rating_id"))
          end
        end

        def inference_input
          previous_profile = { "narrative" => @basis.result.fetch("profile"), "claims" => @prior_claims } if @basis.present?
          { "previous_profile" => previous_profile, "note_changes" => @note_changes }
        end

        def prior_claims
          evidence = @basis.evidence.index_by { |note| note.fetch("rating_id") }
          @basis.result.fetch("conclusions").map do |conclusion|
            supporting_notes = conclusion.fetch("citations").uniq.group_by { |citation| citation.fetch("rating_id") }.map do |id, citations|
              prior_support(evidence.fetch(id), citations)
            end
            conclusion.slice("claim", "explanation").transform_values(&:strip).merge("supporting_notes" => supporting_notes)
          end
        end

        def prior_support(previous_note, citations)
          id = previous_note.fetch("rating_id")
          current_note = @changes.current_notes_by_film[previous_note.fetch("film_id")]
          quotes = citations.pluck("quote")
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

        def recorded_changes
          {
            "note_changes" => @note_changes.map { |change| change.slice("before_rating_id", "after_rating_id") },
            "retained_rating_ids" => @changes.retained.transform_values { |note| note.fetch("rating_id") }
          }
        end

        def contains_null_character?(value)
          case value
          when String then value.include?("\0")
          when Array then value.any? { |item| contains_null_character?(item) }
          when Hash then value.each_value.any? { |item| contains_null_character?(item) }
          end
        end

        def validate_result!(result)
          profile, summary, conclusions = result.values_at("profile", "summary", "conclusions")
          return if profile.empty? && summary.empty? && conclusions.empty?

          preview = summary.strip
          reject_result unless profile.present? && profile.length <= TasteProfileSpecialist::MAXIMUM_PROFILE_LENGTH &&
            preview.present? && preview.length <= TasteProfileSpecialist::MAXIMUM_SUMMARY_LENGTH &&
            !preview.match?(/\R/) && conclusions.any?

          prior_ids = @prior_claims.flat_map { |claim| claim.fetch("supporting_notes").pluck("current_rating_id") }
          eligible = @evidence.notes.index_by { |note| note.fetch("rating_id") }
            .slice(*@note_changes.pluck("after_rating_id"), *prior_ids)
          previous_end = 0
          conclusions.each do |conclusion|
            anchor, claim, explanation, citations = conclusion.values_at("anchor", "claim", "explanation", "citations")
            reject_result unless anchor.present? && claim.present? && explanation.present?
            start = profile.index(anchor)
            reject_result unless start && start >= previous_end && profile.index(anchor, start + 1).nil?

            previous_end = start + anchor.length
            films = citations.map do |citation|
              note = eligible[citation.fetch("rating_id")]
              quote = citation.fetch("quote")
              reject_result unless note.present? && quote.present? && JournalEvidence.unique_quote_start(note.fetch("text"), quote)

              note.fetch("film_id")
            end
            reject_result unless films.uniq.size >= TasteProfileSpecialist::MINIMUM_SUPPORTING_FILMS
          end
        end

        def reject_result
          raise Errors::TasteProfileRefreshFailed.new(reason: :invalid_response, domain_rejection: true)
        end

        def request_inference(context:)
          chat = TasteProfileSpecialist.chat(request_context: context).ask_later(JSON.generate(inference_input))
          if JSON.generate(chat.render).bytesize > MAXIMUM_REQUEST_BYTES
            raise Errors::TasteProfileRefreshFailed.new(reason: :input_limit)
          end

          response = generate(chat)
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

        def generate(chat)
          chat.generate
        rescue RubyLLM::ConfigurationError, RubyLLM::ModelNotFoundError, RubyLLM::Error
          raise
        rescue StandardError
          raise Errors::TasteProfileRefreshFailed.new(reason: :unexpected_failure), cause: nil
        end
      end
    end
  end
end
