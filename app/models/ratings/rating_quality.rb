module Ratings
  class RatingQuality < ApplicationRecord
    module ScoreSources
      RATING_JOURNAL = "rating_journal".freeze
      GLUTTON_PROFILE = "glutton_profile".freeze
      RATING = "rating".freeze

      ALL = [ RATING_JOURNAL, GLUTTON_PROFILE, RATING ].freeze
    end

    belongs_to :rating_quality_set
    belongs_to :quality, class_name: "Registry::Quality"
    has_one :rating, through: :rating_quality_set
    has_one :rating_quality_assessment, through: :rating_quality_set

    validates :score_source, inclusion: { in: ScoreSources::ALL }
    validates :score, numericality: { only_integer: true }
    validate :assessed_quality, on: :create

    def readonly?
      super || persisted?
    end

    def self.current_rating_qualities_for_user(user_id:)
      where(rating_quality_set_id: Rating.current_for_user(user_id).select(:current_rating_quality_set_id))
    end

    private

    def assessed_quality
      unless rating_quality_set&.rating_quality_assessment&.definitions&.key?(quality_id.to_s)
        errors.add(:quality, :invalid)
      end
    end
  end
end
