module Ratings
  class RatingEvidenceJudgment < ApplicationRecord
    belongs_to :rating
    belongs_to :rating_film
    belongs_to :taste_profile_revision, optional: true

    validates :kind, inclusion: { in: %w[journal profile] }
    validates :model, :inference_policy_version, presence: true
    validate :evidence_owner
    validate :complete_batch

    def readonly?
      super || persisted?
    end

    def question_ids(quality_id)
      prefix = kind == "journal" ? "notes_#{rating_id}_" : ""
      names = %w[reinforces ruled_out exception]
      names += %w[praises_execution criticises_execution] if kind == "journal"
      names.index_with { |name| "#{prefix}quality_#{quality_id}_#{name}" }
    end

    def answers_for(quality_id)
      question_ids(quality_id).transform_values { |key| probabilities.fetch(key) }
    end

    private

    def evidence_owner
      return unless rating.present? && rating_film.present?

      errors.add(:rating_film, :invalid) unless rating.rating_film_id == rating_film_id
      if kind == "journal"
        errors.add(:rating, :invalid) unless rating.notes.present? && taste_profile_revision.nil?
      elsif taste_profile_revision&.profile.blank? || taste_profile_revision.taste_profile.user_id != rating_film.user_id
        errors.add(:taste_profile_revision, :invalid)
      end
    end

    def complete_batch
      unless input.is_a?(Hash) && input["reaction"] == rating&.reaction &&
          input["qualities"].is_a?(Hash) && input["qualities"].present? &&
          input["questions"].is_a?(Hash) && provenance.is_a?(Hash) && provenance["business_operation_id"].present?
        errors.add(:input, :invalid)
        return
      end

      ids = input.fetch("qualities").keys.flat_map { |id| question_ids(id).values }.sort
      questions = input.fetch("questions")
      unless questions.keys.sort == ids && questions.values.all? { |question| question.is_a?(Hash) && question["instructions"].present? } &&
          probabilities.is_a?(Hash) && probabilities.keys.sort == ids &&
          probabilities.values.all? { |value| value.is_a?(Numeric) && value.finite? && value.between?(0, 1) }
        errors.add(:probabilities, :invalid)
      end
    end
  end
end
