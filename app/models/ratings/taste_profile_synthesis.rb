module Ratings
  class TasteProfileSynthesis < ApplicationRecord
    belongs_to :taste_profile
    belongs_to :taste_profile_inference, optional: true
    has_one :revision, class_name: "TasteProfileRevision"

    def readonly?
      super || persisted?
    end

    def evidence
      return citation_evidence unless taste_profile_inference.present?
      return taste_profile_inference.evidence if citation_evidence.nil?

      original = taste_profile_inference.evidence.index_by { |note| note.fetch("film_id") }
      citation_evidence.map { |reference| original.fetch(reference.fetch("film_id")).merge(reference) }
    end

    def profile
      taste_profile_inference&.result&.fetch("profile") || ""
    end

    def summary
      normalized_summary || taste_profile_inference&.result&.fetch("summary") || ""
    end

    def revision_attributes
      references = evidence.map { |note| note.slice("rating_id", "film_id", "film_title", "film_release_date") }
      { profile:, summary:, annotations:, journal_references: references }
    end
  end
end
