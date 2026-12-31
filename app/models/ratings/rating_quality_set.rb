module Ratings
  class RatingQualitySet < ApplicationRecord
    belongs_to :rating
    belongs_to :rating_quality_assessment, optional: true
    has_many :rating_qualities
    has_many :qualities, through: :rating_qualities, class_name: "Registry::Quality"

    validates :scoring_policy_version, presence: true, unless: :baseline_observed_at?
    validate :same_rating, unless: :baseline_observed_at?

    def readonly?
      super || persisted?
    end

    def accepted_at
      comparison_at unless baseline_observed_at?
    end

    def verify_membership!
      expected = rating_quality_assessment.definitions.keys.map(&:to_i).sort
      raise Errors::QualityApplicationUnavailable unless rating_qualities.order(:quality_id).pluck(:quality_id) == expected
    end

    private

    def same_rating
      errors.add(:rating_quality_assessment, :invalid) unless rating_quality_assessment&.rating_id == rating_id
    end
  end
end
