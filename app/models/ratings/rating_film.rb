module Ratings
  class RatingFilm < ApplicationRecord
    NOT_RATED = "not_rated".freeze

    belongs_to :user, class_name: "Identity::User"
    belongs_to :film, class_name: "Registry::Film"
    has_many :ratings
    has_one :current_rating, -> { order(id: :desc) }, class_name: "Rating"

    validates :film_id, uniqueness: { scope: :user_id }
    validates :dismissed, :suppressed, inclusion: { in: [ true, false ] }

    scope :dismissed, -> { where(dismissed: true) }
    scope :rated, -> { where(id: Rating.select(:rating_film_id)) }
    scope :not_rated, -> { where.not(id: Rating.select(:rating_film_id)) }
    scope :pending, -> { not_rated.where(dismissed: false, suppressed: false) }

    def self.rated_at_least?(user:, minimum:)
      rated.where(user:).offset(minimum - 1).exists?
    end

    def can_submit_rating?
      !ratings.exists?
    end

    def accepted_quality_definitions
      film.qualities.order(:id).to_h do |quality|
        [ quality.id.to_s, { "name" => quality.name, "match_rule" => quality.match_rule, "not_sufficient" => quality.not_sufficient } ]
      end
    end

    def submit_rating!(value:, notes: nil)
      transaction do
        raise Ratings::Errors::AlreadyRated unless can_submit_rating?

        create_rating!(value:, notes:, previous_rating: nil)
      end
    end

    def revise_rating!(previous_rating_id:, value:, notes: nil)
      transaction(requires_new: true) do
        previous_rating = ratings.order(id: :desc).first
        raise Ratings::Errors::RevisionUnavailable unless previous_rating.present?
        raise Ratings::Errors::StaleRating unless previous_rating.id == previous_rating_id

        create_rating!(value:, notes:, previous_rating:)
      end
    end

    def can_suppress?
      !suppressed?
    end

    def suppress!
      raise Ratings::Errors::SuppressionUnavailable unless can_suppress?

      update!(suppressed: true)
      self
    end

    def can_release_suppression?
      suppressed?
    end

    def release_suppression!
      raise Ratings::Errors::SuppressionReleaseUnavailable unless can_release_suppression?

      update!(suppressed: false)
      self
    end

    def can_dismiss?
      !dismissed?
    end

    def dismiss!(reopened: false)
      permitted = if reopened
        dismissed? && can_submit_rating?
      else
        can_dismiss?
      end
      raise Ratings::Errors::DismissalUnavailable unless permitted

      update!(dismissed: true, dismissed_at: Time.current)
      self
    end

    private

    def create_rating!(value:, notes:, previous_rating:)
      raise Errors::InvalidNotes unless notes.nil? || notes.is_a?(String)

      rating = ratings.create!(value:, notes: notes&.gsub(/\r\n?/, "\n").presence)
      rating.request_profile_refresh_if_notes_changed!(previous_rating:)
      rating
    end
  end
end
