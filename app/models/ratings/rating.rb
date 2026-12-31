module Ratings
  class Rating < ApplicationRecord
    module Values
      BRILLIANT = "brilliant".freeze
      PRETTY_GOOD = "pretty_good".freeze
      NOT_FOR_ME = "not_for_me".freeze
      GARBAGE = "garbage".freeze

      ALL = [ BRILLIANT, PRETTY_GOOD, NOT_FOR_ME, GARBAGE ].freeze
    end

    MAX_NOTES_LENGTH = 8_000

    after_create do
      Monitoring::TraceContext.capture!(rating_id: id) if notes.present?
      ActivityMonitoring.record_metadata(rating_id: id)
    end

    belongs_to :rating_film
    belongs_to :current_rating_quality_set, class_name: "RatingQualitySet", optional: true
    has_many :rating_evidence_judgments
    has_many :rating_quality_sets
    has_many :rating_qualities, through: :rating_quality_sets
    has_many :rating_quality_assessments

    scope :current, -> { where(id: Rating.group(:rating_film_id).select("MAX(id)")) }
    scope :current_for_user, ->(user_id) { current.joins(:rating_film).where(rating_films: { user_id: }) }
    scope :film_values, -> { joins(:rating_film).select("rating_films.film_id", "ratings.value") }
    scope :with_notes, -> { where.not(notes: [ nil, "" ]) }

    validates :notes, length: { maximum: MAX_NOTES_LENGTH }, allow_nil: true
    validate :recognized_value

    def reaction
      [ Values::BRILLIANT, Values::PRETTY_GOOD ].include?(value) ? "liked" : "disliked"
    end

    # Acceptance holds the account, rating film, rating and live vocabulary locks.
    def apply_quality_assessment!(assessment:, expected_head:, scoring_version:)
      with_lock(requires_new: true) do
        unless current_rating_quality_set_id == expected_head && rating_film.ratings.maximum(:id) == id &&
            assessment.rating_id == id && assessment.persisted?
          raise Errors::QualityApplicationUnavailable
        end

        set = rating_quality_sets.create!(rating_quality_assessment: assessment, scoring_policy_version: scoring_version,
          comparison_at: Time.current)
        direct = assessment.decisions.fetch("journal")
        inferred = assessment.decisions.fetch("profile")
        assessment.definitions.each_key do |key|
          decision = direct.fetch(key)
          profile_decision = inferred.fetch(key) if decision.nil? && assessment.taste_profile_revision&.profile.present?
          score_source, score = RatingQualityScores.for(rating_value: value, direct: decision, inferred: profile_decision)
          set.rating_qualities.create!(quality_id: key, score_source:, score:)
        end
        set.verify_membership!
        update!(current_rating_quality_set: set)
        set
      end
    end

    def request_profile_refresh_if_notes_changed!(previous_rating:)
      return if notes == previous_rating&.notes

      TasteProfileRefreshRequest.request_or_supersede!(user_id: rating_film.user_id)
    end

    def publish_event!
      DomainEvents::Publication::Publish.call(user_id: rating_film.user_id, publisher: Ratings::Events::PUBLISHING_DOMAIN,
        stream_key: "film:#{rating_film.film_id}", name: Ratings::Events::RATING_SUBMITTED, schema_version: 1,
        payload: { user_id: rating_film.user_id, film_id: rating_film.film_id, rating_id: id, value: })
    end

    private

    def recognized_value
      # External choices must match before Active Record's string coercion.
      errors.add(:value, :inclusion) unless Values::ALL.include?(value_before_type_cast)
    end
  end
end
