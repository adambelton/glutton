module Ratings
  class RatingQuality < ApplicationRecord
    module Classifications
      UNEXPRESSED = "unexpressed".freeze
      IMPLICITLY_EXPRESSED = "implicitly_expressed".freeze
      EXPLICITLY_EXPRESSED = "explicitly_expressed".freeze

      ALL = [ UNEXPRESSED, IMPLICITLY_EXPRESSED, EXPLICITLY_EXPRESSED ].freeze
    end

    module ScoreSources
      RATING_JOURNAL = "rating_journal".freeze
      GLUTTON_PROFILE = "glutton_profile".freeze
      RATING = "rating".freeze

      ALL = [ RATING_JOURNAL, GLUTTON_PROFILE, RATING ].freeze
    end

    belongs_to :rating
    belongs_to :rating_quality_assessment, foreign_key: :rating_quality_eval_id, inverse_of: :rating_qualities
    belongs_to :quality, class_name: "Registry::Quality"

    validates :classification, inclusion: { in: Classifications::ALL }
    validates :score_source, inclusion: { in: ScoreSources::ALL }
    validates :score, numericality: { only_integer: true }

    # Returns the rows from the latest applied score set for each current rating revision.
    def self.current_rating_qualities_for_user(user_id:)
      ratings = Rating.current_for_user(user_id)
      scores = where(rating_id: ratings.select(:id))
      scores.where(rating_quality_eval_id: scores.group(:rating_id).select("MAX(rating_quality_eval_id)"))
    end
  end
end
