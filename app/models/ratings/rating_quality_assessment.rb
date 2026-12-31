module Ratings
  class RatingQualityAssessment < ApplicationRecord
    module Determinations
      REINFORCES = "reinforces".freeze
      RULED_OUT = "ruled_out".freeze
      EXCEPTION = "exception".freeze
      PRAISES_EXECUTION = "praises_execution".freeze
      CRITICISES_EXECUTION = "criticises_execution".freeze

      PREFERENCE = [ REINFORCES, RULED_OUT, EXCEPTION ].freeze
      JOURNAL = (PREFERENCE + [ PRAISES_EXECUTION, CRITICISES_EXECUTION ]).freeze
    end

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
      decisions.fetch(RatingEvidenceJudgment::Kinds::JOURNAL).select { |_, decision| decision.nil? }.keys
    end

    def resolved_evidence_for(quality_id)
      journal = decisions.fetch(RatingEvidenceJudgment::Kinds::JOURNAL).fetch(quality_id)
      return [ RatingQuality::ScoreSources::RATING_JOURNAL, journal ] unless journal.nil?

      if profile_origins.present?
        profile = decisions.fetch(RatingEvidenceJudgment::Kinds::PROFILE).fetch(quality_id)
        return [ RatingQuality::ScoreSources::GLUTTON_PROFILE, profile ] unless profile.nil?
      end

      [ RatingQuality::ScoreSources::RATING, nil ]
    end

    private

    def complete_interpretation
      return unless rating.present? && film_quality_set.present?

      unless film_quality_set.film_id == rating.rating_film.film_id &&
          definitions.is_a?(Hash) && definitions.keys.sort == film_quality_set.film_qualities.pluck(:quality_id).map(&:to_s).sort &&
          decisions.is_a?(Hash) && RatingEvidenceJudgment::Kinds::ALL.all? { |kind| decisions[kind].is_a?(Hash) } &&
          profile_origins.is_a?(Hash)
        errors.add(:definitions, :invalid)
        return
      end
      errors.add(:journal_judgment, :invalid) unless valid_journal?
      errors.add(:profile_origins, :invalid) unless valid_profile?
    end

    def valid_journal?
      journal = decisions.fetch(RatingEvidenceJudgment::Kinds::JOURNAL)
      return false unless journal.keys.sort == definitions.keys.sort
      return journal.values.all?(&:nil?) && journal_judgment.nil? if rating.notes.blank?

      journal_judgment&.kind == RatingEvidenceJudgment::Kinds::JOURNAL && journal_judgment.rating_id == rating_id &&
        journal_judgment.input.fetch("qualities") == definitions &&
        (journal.values.compact - Determinations::JOURNAL).empty?
    end

    def valid_profile?
      profile = decisions.fetch(RatingEvidenceJudgment::Kinds::PROFILE)
      if taste_profile_revision.present?
        return false if unresolved_ids.empty? || taste_profile_revision.taste_profile.user_id != rating.rating_film.user_id
      end
      return profile.empty? && profile_origins.empty? if taste_profile_revision&.profile.blank?
      return false unless profile.keys.sort == unresolved_ids.sort &&
        (profile.values.compact - Determinations::PREFERENCE).empty?

      batches = profile_judgments.to_a
      expected = {}
      profile.each_key do |id|
        batch = batches.find do |candidate|
          ids = candidate.question_ids(id).values
          ids.present? && ids.all? { |key| profile_origins[key] == candidate.id }
        end
        return false unless batch&.kind == RatingEvidenceJudgment::Kinds::PROFILE && batch.rating_film_id == rating.rating_film_id &&
          batch.taste_profile_revision_id == taste_profile_revision_id && batch.input.fetch("reaction") == rating.reaction &&
          batch.input.fetch("qualities")[id] == definitions.fetch(id)

        expected.merge!(batch.question_ids(id).values.index_with(batch.id))
      end
      expected == profile_origins
    end
  end
end
