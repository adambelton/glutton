module Registry
  class FilmQuality < ApplicationRecord
    belongs_to :film
    belongs_to :film_quality_set
    belongs_to :quality
    belongs_to :film_quality_assessment, optional: true

    scope :current, -> { where(film_quality_set_id: Film.select(:current_film_quality_set_id)) }

    validate :assessment_provenance
    validate :generated_membership, on: :create

    def readonly?
      super || persisted?
    end

    private

    # Observed rows come exclusively from the cutover. Generated members must
    # share the set origin and exhaust its unique selected quality IDs at publication.
    def generated_membership
      errors.add(:film_quality_set, :invalid) if film_quality_set&.baseline_observed_at?
    end

    def assessment_provenance
      if film_quality_set.present? && (film_quality_set.film_id != film_id ||
          (film_quality_set.accepted_at? && film_quality_set.film_quality_assessment_id != film_quality_assessment_id))
        errors.add(:film_quality_set, :invalid)
      end
      if film_quality_assessment.present? && !film_quality_assessment.supports_association?(film_id:, quality_id:)
        errors.add(:film_quality_assessment, :invalid)
      end
    end
  end
end
