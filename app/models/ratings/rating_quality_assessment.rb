module Ratings
  class RatingQualityAssessment < ApplicationRecord
    belongs_to :rating
    belongs_to :film_quality_set, class_name: "Registry::FilmQualitySet"
    belongs_to :journal_judgment, class_name: "RatingEvidenceJudgment", optional: true
    belongs_to :taste_profile_revision, optional: true
    has_many :rating_quality_sets
    has_many :rating_qualities, through: :rating_quality_sets

    validates :composition_policy_version, presence: true
    validate :complete_interpretation

    def readonly?
      super || persisted?
    end

    def profile_judgments
      RatingEvidenceJudgment.where(id: profile_origins.values.uniq)
    end

    def unresolved_ids
      decisions.fetch("journal").select { |_, decision| decision.nil? }.keys
    end

    private

    def complete_interpretation
      return unless rating.present? && film_quality_set.present?

      unless film_quality_set.film_id == rating.rating_film.film_id &&
          definitions.is_a?(Hash) && definitions.keys.sort == film_quality_set.film_qualities.pluck(:quality_id).map(&:to_s).sort &&
          decisions.is_a?(Hash) && decisions["journal"].is_a?(Hash) && decisions["profile"].is_a?(Hash) &&
          profile_origins.is_a?(Hash)
        errors.add(:definitions, :invalid)
        return
      end
      errors.add(:journal_judgment, :invalid) unless valid_journal?
      errors.add(:profile_origins, :invalid) unless valid_profile?
    end

    def valid_journal?
      direct = decisions.fetch("journal")
      return false unless direct.keys.sort == definitions.keys.sort
      return direct.values.all?(&:nil?) && journal_judgment.nil? if rating.notes.blank?

      journal_judgment&.kind == "journal" && journal_judgment.rating_id == rating_id &&
        journal_judgment.input.fetch("qualities") == definitions &&
        (direct.values.compact - %w[reinforces ruled_out exception praises_execution criticises_execution]).empty?
    end

    def valid_profile?
      inferred = decisions.fetch("profile")
      if taste_profile_revision.present?
        return false if unresolved_ids.empty? || taste_profile_revision.taste_profile.user_id != rating.rating_film.user_id
      end
      return inferred.empty? && profile_origins.empty? if taste_profile_revision&.profile.blank?
      return false unless inferred.keys.sort == unresolved_ids.sort &&
        (inferred.values.compact - %w[reinforces exception ruled_out]).empty?

      batches = profile_judgments.index_by(&:id)
      profile_origins.size == inferred.size * 3 && inferred.keys.all? do |id|
        batch = batches[profile_origins["quality_#{id}_reinforces"]]
        batch&.kind == "profile" && batch.rating_film_id == rating.rating_film_id &&
          batch.taste_profile_revision_id == taste_profile_revision_id &&
          batch.input.fetch("reaction") == rating.reaction && batch.input.fetch("qualities")[id] == definitions.fetch(id) &&
          batch.question_ids(id).values.all? { |key| profile_origins[key] == batch.id }
      end
    end
  end
end
