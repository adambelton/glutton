module Ratings
  module TasteProfiling
    class RefreshTasteProfile
      class BuildTasteProfileSynthesis
        VERSION = "1".freeze

        def self.current_policy?(revision)
          revision.processing_policy_version == VERSION
        end

        def initialize(evidence:, inference:)
          @evidence, @inference = evidence, inference
        end

        def call
          unless @inference.present? == @evidence.sufficient? && (@inference.nil? || @evidence.equivalent?(@inference.evidence))
            raise Errors::TasteProfileRefreshFailed.new(reason: :stale_inputs)
          end

          result = @inference&.result
          { taste_profile_inference: @inference, processing_policy_version: VERSION, journal_references: @evidence.journal_references,
            profile: result&.fetch("profile") || "", summary: result&.fetch("summary")&.strip || "",
            annotations: result.present? ? annotations(result) : [] }
        end

        private

        def annotations(result)
          retained = @evidence.comparison(@inference.evidence).retained
          result.fetch("conclusions").map do |conclusion|
            anchor, claim, explanation, citations = conclusion.values_at("anchor", "claim", "explanation", "citations")
            mapped = citations.map do |citation|
              note = retained.fetch(citation.fetch("rating_id"))
              quote = citation.fetch("quote")
              start = note.fetch("text").index(quote)
              { "rating_id" => note.fetch("rating_id"), "start_offset" => start, "end_offset" => start + quote.length }
            end
            { "claim" => claim.strip, "end_offset" => result.fetch("profile").index(anchor) + anchor.length,
              "explanation" => explanation.strip, "citations" => mapped.uniq }
          end
        end
      end
    end
  end
end
