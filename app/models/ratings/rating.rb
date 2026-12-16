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
      ActivityMonitoring.current_operation_span&.set_rating_id(id)
    end

    belongs_to :rating_film
    has_many :rating_qualities
    has_many :rating_quality_evals

    scope :current, -> { where(id: Rating.group(:rating_film_id).select("MAX(id)")) }
    scope :current_for_user, ->(user_id) { current.joins(:rating_film).where(rating_films: { user_id: }) }
    scope :film_values, -> { joins(:rating_film).select("rating_films.film_id", "ratings.value") }
    scope :with_notes, -> { where.not(notes: [ nil, "" ]) }

    validates :notes, length: { maximum: MAX_NOTES_LENGTH }, allow_nil: true
    validate :recognized_value

    def can_assess_qualities_for?(profile_revision_id, journal_policy:, profile_policy:)
      applied = current_rating_quality_eval
      return true unless applied.present?
      return true if policies_outdated_for?(applied, journal_policy:, profile_policy:)

      !applied.covers_profile_revision?(profile_revision_id)
    end

    def assessment_policies_outdated?(journal_policy:, profile_policy:)
      applied = current_rating_quality_eval
      applied.present? && policies_outdated_for?(applied, journal_policy:, profile_policy:)
    end

    def apply_quality_evaluation!(evaluation:)
      rating_film.with_lock(requires_new: true) do
        raise Errors::QualityAssessmentFailed.new(reason: :stale_rating) unless rating_film.ratings.maximum(:id) == id
        raise Errors::QualityApplicationUnavailable unless evaluation.persisted? && evaluation.rating == self
        journal_policy = QualityScoring::CheckJournalEvidence.question_policy
        profile_policy = QualityScoring::CheckProfileEvidence.question_policy
        next if policies_outdated_for?(evaluation, journal_policy:, profile_policy:)
        next unless can_assess_qualities_for?(evaluation.profile_revision_id, journal_policy:, profile_policy:)

        if assessment_policies_outdated?(journal_policy:, profile_policy:)
          current_profile_id = TasteProfile.find_by(user_id: rating_film.user_id)&.current_revision&.id
          next unless evaluation.profile_revision_id == current_profile_id
          next unless evaluation.output.fetch("qualities") == rating_film.accepted_quality_definitions
        end

        ensure_journal_evidence_current!(evaluation, journal_policy:, profile_policy:) if evaluation.profile_revision_id.present?
        apply_quality_scores!(evaluation)
        true
      end
    end

    def journal_evidence_for_reassessment(journal_policy:, profile_policy:)
      applied = current_rating_quality_eval
      return unless applied.present?
      return if notes.present? && !applied.uses_journal_policy?(journal_policy)
      if applied.profile_question_policy_outdated?(profile_policy)
        return unless applied.output.fetch("qualities") == rating_film.accepted_quality_definitions
      end

      applied.journal_evidence_for_reassessment
    end

    def profile_evidence_for_reassessment
      current_rating_quality_eval&.profile_evidence_for_reassessment
    end

    def request_profile_refresh_if_notes_changed!(previous_rating:)
      return if notes == previous_rating&.notes

      TasteProfileRefreshRequest.mark_pending!(user_id: rating_film.user_id)
    end

    def publish_event!
      DomainEvents::Publication::Publish.call(user_id: rating_film.user_id, publisher: Ratings::Events::PUBLISHING_DOMAIN,
        stream_key: "film:#{rating_film.film_id}", name: Ratings::Events::RATING_SUBMITTED, schema_version: 1,
        payload: { user_id: rating_film.user_id, film_id: rating_film.film_id, rating_id: id, value: })
    end

    private

    def policies_outdated_for?(evaluation, journal_policy:, profile_policy:)
      (notes.present? && !evaluation.uses_journal_policy?(journal_policy)) ||
        evaluation.profile_question_policy_outdated?(profile_policy)
    end

    def ensure_journal_evidence_current!(evaluation, journal_policy:, profile_policy:)
      source = journal_evidence_for_reassessment(journal_policy:, profile_policy:)&.fetch("explicit_source_evaluation_id")
      return if source == evaluation.inherited_explicit_evaluation_id

      raise Errors::QualityAssessmentFailed.new(reason: :explicit_evidence_changed)
    end

    def apply_quality_scores!(evaluation)
      evidence = evaluation.quality_evidence
      evidence.fetch(:quality_ids).each do |quality_id|
        score_source, score, classification = RatingQualityScores.for(rating_value: value,
          direct: evidence.fetch(:direct)[quality_id], inferred: evidence.fetch(:inferred)[quality_id])
        rating_qualities.create!(rating_quality_eval: evaluation, quality_id:, score_source:, score:, classification:)
      end
    end

    def current_rating_quality_eval
      rating_quality_evals.joins(:rating_qualities).order(id: :desc).first
    end

    def recognized_value
      # External choices must match before Active Record's string coercion.
      errors.add(:value, :inclusion) unless Values::ALL.include?(value_before_type_cast)
    end
  end
end
