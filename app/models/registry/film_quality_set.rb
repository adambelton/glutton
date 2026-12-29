module Registry
  class FilmQualitySet < ApplicationRecord
    belongs_to :film
    belongs_to :film_quality_assessment, optional: true
    has_many :film_qualities, dependent: :restrict_with_exception
    has_many :qualities, through: :film_qualities

    validate :generated_origin, unless: :baseline_observed_at?

    def readonly?
      super || persisted?
    end

    def verify_membership!
      expected = film_quality_assessment.output.fetch("selected_quality_ids").sort
      actual = film_qualities.order(:quality_id).pluck(:quality_id, :film_quality_assessment_id)
      unless actual == expected.map { |id| [ id, film_quality_assessment_id ] }
        raise Errors::AssignmentFailed.new(reason: :invalid_response)
      end
    end

    private

    def generated_origin
      unless film_quality_assessment.present? && film_quality_assessment.film_id == film_id &&
          film_quality_assessment.output["status"] == "completed" && film_quality_assessment.film_quality_judgment_id.present?
        errors.add(:film_quality_assessment, :invalid)
      end
    end
  end
end
