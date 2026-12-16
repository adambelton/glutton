module Registry
  class FilmQuality < ApplicationRecord
    belongs_to :film
    belongs_to :quality
    belongs_to :film_quality_assessment, foreign_key: :film_quality_eval_id, inverse_of: :film_qualities, optional: true

    validate :assessment_provenance

    private

    def assessment_provenance
      if film_quality_assessment.present? && !film_quality_assessment.supports_association?(film_id:, quality_id:)
        errors.add(:film_quality_assessment, :invalid)
      end
    end
  end
end
