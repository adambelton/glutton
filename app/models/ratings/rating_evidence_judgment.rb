module Ratings
  class RatingEvidenceJudgment < ApplicationRecord
    module Kinds
      JOURNAL = "journal".freeze
      PROFILE = "profile".freeze

      ALL = [ JOURNAL, PROFILE ].freeze
    end

    belongs_to :rating
    belongs_to :rating_film
    belongs_to :taste_profile_revision, optional: true

    validates :kind, inclusion: { in: Kinds::ALL }
    validates :model, :inference_policy_version, presence: true
    validate :evidence_owner
    validate :complete_batch

    def readonly?
      super || persisted?
    end

    def self.question_prefix(quality_id, journal_rating_id: nil)
      prefix = "notes_#{journal_rating_id}_" if journal_rating_id.present?
      "#{prefix}quality_#{quality_id}_"
    end

    def question_ids(quality_id)
      prefix = self.class.question_prefix(quality_id, journal_rating_id: (rating_id if kind == Kinds::JOURNAL))
      input.fetch("questions").keys.select { |key| key.start_with?(prefix) }.index_by { |key| key.delete_prefix(prefix) }
    end

    def answers_for(quality_id)
      question_ids(quality_id).transform_values { |key| probabilities.fetch(key) }
    end

    def verify_answers!
      raise Errors::QualityAssessmentFailed.new(reason: :invalid_response) unless complete_answers?
    end

    private

    def evidence_owner
      return unless rating.present? && rating_film.present?

      errors.add(:rating_film, :invalid) unless rating.rating_film_id == rating_film_id
      if kind == Kinds::JOURNAL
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

      questions = input.fetch("questions")
      groups = input.fetch("qualities").keys.map { |id| question_ids(id) }
      scope = groups.first.keys.sort
      unless scope.present? && scope.none?(&:blank?) && groups.all? { |group| group.keys.sort == scope } &&
          groups.flat_map(&:values).sort == questions.keys.sort &&
          questions.values.all? { |question| question.is_a?(Hash) && question["instructions"].present? }
        errors.add(:input, :invalid)
      end
      errors.add(:probabilities, :invalid) unless complete_answers?
    end

    def complete_answers?
      probabilities.is_a?(Hash) && probabilities.keys.sort == input.fetch("questions").keys.sort &&
        probabilities.values.all? { |value| value.is_a?(Numeric) && value.finite? && value.between?(0, 1) }
    end
  end
end
