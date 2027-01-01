module Ratings
  class TasteProfileRevision < ApplicationRecord
    belongs_to :taste_profile
    belongs_to :taste_profile_inference, optional: true

    def insufficient_evidence?
      profile.empty? && journal_references.present?
    end

    def cleared?
      profile.empty? && !TasteProfiling::RefreshTasteProfile::JournalEvidence.new(journal_references).sufficient?
    end

    # A resubmission creates a new rating. Resolve the accepted IDs, never the latest.
    def evidence
      return [] if journal_references.empty?

      texts = Rating.joins(:rating_film).where(id: journal_references.pluck("rating_id"),
        rating_films: { user_id: taste_profile.user_id }).pluck(:id, :notes).to_h
      journal_references.map { |note| note.merge("text" => texts.fetch(note.fetch("rating_id"))) }
    end

    def readonly?
      super || persisted?
    end
  end
end
