module Ratings
  module TasteProfiling
    class RefreshTasteProfile
      class BuildTasteProfileSynthesis
        VERSION = "1".freeze
        MAXIMUM_PROFILE_LENGTH = 6_000
        MAXIMUM_SUMMARY_LENGTH = 500

        def self.current_policy?(synthesis)
          synthesis.present? && synthesis.processing_policy_version == VERSION
        end

        def initialize(user_id:, evidence:, inference:)
          @user_id, @evidence, @inference = user_id, evidence, inference
          @version = VERSION
        end

        def call
          existing = compatible(TasteProfile.find_by(user_id: @user_id))
          return existing if existing.present?

          interpretation = interpret
          TasteProfile.with_active_owner(@user_id) do |user, profile|
            unless @evidence.valid_references?(user_id: @user_id) &&
                (@inference.nil? || @inference.taste_profile_id == profile&.id)
              raise Errors::TasteProfileRefreshFailed.new(reason: :stale_inputs)
            end
            profile ||= TasteProfile.create!(user:)
            compatible(profile) || profile.syntheses.create!(taste_profile_inference: @inference,
              processing_policy_version: @version, **interpretation)
          end
        end

        private

        def compatible(profile)
          return unless profile.present?

          candidates = profile.syntheses.where(taste_profile_inference: @inference, processing_policy_version: @version)
          current = profile.current_revision
          if current.present?
            published = candidates.find_by(id: current.taste_profile_synthesis_id)
            return published if published.present? && @evidence.equivalent?(published.evidence)
          end

          # An earlier publication cannot become current again. A return to the
          # same evidence after a different publication needs a fresh acceptance.
          candidates.where.missing(:revision).order(:id).detect { |candidate| @evidence.equivalent?(candidate.evidence) }
        end

        def interpret
          unless @inference.present?
            invalid_response if @evidence.sufficient?
            return { annotations: [], citation_evidence: @evidence.notes }
          end

          # Every original note was sent as a change or retained support. Resolve
          # quotes only from those IDs, even when the same journal was resubmitted.
          @retained = @evidence.comparison(@inference.evidence).retained
          @notes_by_rating = @evidence.notes.index_by { |note| note.fetch("rating_id") }
          invalid_response unless @evidence.sufficient? && @evidence.equivalent?(@inference.evidence)
          profile, conclusions, summary = @inference.result.values_at("profile", "conclusions", "summary")
          unless @inference.evidence == @evidence.notes
            citation_evidence = @evidence.notes.map { |note| note.slice("rating_id", "film_id", "film_release_date") }
          end
          if profile == "" && conclusions == [] && summary == ""
            return { annotations: [], citation_evidence: }
          end

          invalid_response unless profile.present? && profile.length <= MAXIMUM_PROFILE_LENGTH
          normalized = validated_summary(summary)
          { normalized_summary: normalized == summary ? nil : normalized,
            annotations: validated_conclusions(profile, conclusions), citation_evidence: }
        end

        def validated_summary(summary)
          invalid_response unless summary.is_a?(String)

          summary = summary.strip
          invalid_response unless summary.present? && summary.length <= MAXIMUM_SUMMARY_LENGTH && !summary.match?(/\R/)
          summary
        end

        def validated_conclusions(profile, conclusions)
          invalid_response unless conclusions.is_a?(Array) && conclusions.any?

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
            validated_citations = citations.map { |citation| validated_citation(citation) }.uniq
            film_ids = validated_citations.map { |citation| @notes_by_rating.fetch(citation.fetch("rating_id")).fetch("film_id") }
            invalid_response if film_ids.uniq.size < TasteProfile::MINIMUM_SUPPORTING_FILMS

            { "claim" => claim.strip, "end_offset" => previous_end, "explanation" => explanation.strip,
              "citations" => validated_citations }
          end
        end

        def validated_citation(citation)
          invalid_response unless citation.is_a?(Hash)

          rating_id, quote = citation.values_at("rating_id", "quote")
          invalid_response unless rating_id.is_a?(Integer) && @retained.key?(rating_id) &&
            quote.is_a?(String) && quote.present?

          note = @retained.fetch(rating_id)
          text = note.fetch("text")
          start = JournalEvidence.unique_quote_start(text, quote)
          invalid_response unless start

          { "rating_id" => note.fetch("rating_id"), "start_offset" => start, "end_offset" => start + quote.length }
        end

        def invalid_response
          raise Errors::TasteProfileRefreshFailed.new(reason: :invalid_response, domain_rejection: true)
        end
      end
    end
  end
end
