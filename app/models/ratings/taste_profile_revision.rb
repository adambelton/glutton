module Ratings
  class TasteProfileRevision < ApplicationRecord
    belongs_to :taste_profile
    belongs_to :taste_profile_revision_eval

    def summary
      TasteProfileRevisionEval.where(id: taste_profile_revision_eval_id).pick(Arel.sql("output->>'summary'"))
    end

    def insufficient_evidence?
      profile.empty? && notes.present?
    end

    def incremental_synthesis_basis
      return if profile.blank?

      output = taste_profile_revision_eval.output
      { revision_id: id, profile:, evidence: output.fetch("evidence"), annotations: }
    end

    def readonly?
      super || persisted?
    end
  end
end
