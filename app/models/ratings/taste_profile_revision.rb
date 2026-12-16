module Ratings
  class TasteProfileRevision < ApplicationRecord
    belongs_to :taste_profile
    belongs_to :taste_profile_synthesis, foreign_key: :taste_profile_revision_eval_id

    def summary
      TasteProfileSynthesis.where(id: taste_profile_revision_eval_id).pick(Arel.sql("output->>'summary'"))
    end

    def insufficient_evidence?
      profile.empty? && notes.present?
    end

    def incremental_synthesis_basis
      return if profile.blank?

      output = taste_profile_synthesis.output
      { revision_id: id, profile:, evidence: output.fetch("evidence"), annotations: }
    end

    def synthesis_policy_outdated?(prompt)
      return false if notes.pluck("film_id").uniq.size < TasteProfile::MINIMUM_SUPPORTING_FILMS

      synthesis = taste_profile_synthesis.output["synthesis"]
      synthesis.present? && synthesis["prompt"]&.slice("instructions", "schema") != prompt.slice("instructions", "schema")
    end

    def readonly?
      super || persisted?
    end
  end
end
