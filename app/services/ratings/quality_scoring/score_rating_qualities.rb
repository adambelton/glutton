module Ratings
  module QualityScoring
    class ScoreRatingQualities
      OPERATION_NAME = "assess-rating-qualities".freeze
      private_constant :OPERATION_NAME

      def self.call(rating_id:)
        Rating.with_connection do |connection|
          # Single-rating and profile-publication jobs can score the same rating.
          # A session lock serializes them without a transaction around provider I/O.
          key = ActiveRecord::Relation::QueryAttribute.new("lock_key", "ratings.quality_scoring:#{rating_id}", ActiveRecord::Type::String.new)
          connection.exec_query("SELECT pg_advisory_lock(hashtextextended($1, 0))::text", "Rating assessment lock", [ key ])
          begin
            new(rating_id:).call
          ensure
            connection.exec_query("SELECT pg_advisory_unlock(hashtextextended($1, 0))", "Rating assessment unlock", [ key ])
          end
        end
      end

      def initialize(rating_id:)
        @rating_id = rating_id
        @journal_policy = CheckJournalEvidence.question_policy
        @profile_policy = CheckProfileEvidence.question_policy
      end

      def call
        rating = Rating.find(@rating_id)
        rating_film = rating.rating_film
        ensure_current!(rating_film, rating)
        profile_revision = TasteProfile.find_by(user_id: rating_film.user_id)&.current_revision
        unless rating.can_assess_qualities_for?(profile_revision&.id, journal_policy: @journal_policy, profile_policy: @profile_policy)
          ActivityMonitoring.record_outcome(ActivityMonitoring::BusinessOutcomes::ALREADY_ASSESSED)
          return
        end

        journal_evidence = rating.journal_evidence_for_reassessment(journal_policy: @journal_policy, profile_policy: @profile_policy)
        qualities = journal_evidence&.fetch("qualities") || rating_film.accepted_quality_definitions
        if qualities.empty?
          ActivityMonitoring.record_outcome(ActivityMonitoring::BusinessOutcomes::NO_QUALITIES)
          return
        end

        notes = rating.notes.present? ? { rating.id.to_s => rating.notes } : {}
        judgment_session = EvidenceJudgmentSession.new(user: rating_film.user)
        assessment = ActivityMonitoring.operation(OPERATION_NAME, rating_id: rating.id,
          business_operation_id: judgment_session.business_operation_id, note_count: notes.size, quality_count: qualities.size,
          expected_failure: method(:expected_outcome)) do |operation|
          trace_id = ActivityMonitoring.operation_correlation_id
          assessment = assess_and_record(rating:, notes:, qualities:, profile_revision:, trace_id:, journal_evidence:, judgment_session:)
          operation.record_outcome(assessment_outcome(assessment))
          operation.record_metadata(rating_quality_assessment_id: assessment.id) if assessment.present?
          assessment
        end

        ActivityMonitoring.record_outcome(assessment_outcome(assessment))
        assessment
      end

      private

      def expected_outcome(error)
        ActivityMonitoring::BusinessOutcomes::SUPERSEDED if error.is_a?(Errors::QualityAssessmentFailed) && error.reason == :stale_rating
      end

      def assessment_outcome(assessment)
        assessment.present? ? ActivityMonitoring::BusinessOutcomes::ASSESSED : ActivityMonitoring::BusinessOutcomes::SUPERSEDED
      end

      def assess_and_record(rating:, notes:, qualities:, profile_revision:, trace_id:, journal_evidence:, judgment_session:)
        assessment = AssessRatingQualities.new(notes:, qualities:, rating_value: rating.value, profile_revision_id: profile_revision&.id,
          profile: profile_revision&.profile, trace_id:, journal_evidence:,
          profile_evidence: rating.profile_evidence_for_reassessment).call(judgment_session:)
        record_and_apply(rating:, assessment:)
      rescue Errors::QualityAssessmentFailed => error
        raise unless error.reason == :explicit_evidence_changed
        return unless rating.can_assess_qualities_for?(profile_revision&.id, journal_policy: @journal_policy, profile_policy: @profile_policy)

        journal_evidence = rating.journal_evidence_for_reassessment(journal_policy: @journal_policy, profile_policy: @profile_policy)
        assessment = AssessRatingQualities.new(notes:, qualities:, rating_value: rating.value, profile_revision_id: profile_revision&.id,
          profile: profile_revision&.profile, trace_id:, journal_evidence:,
          profile_evidence: rating.profile_evidence_for_reassessment, previous_assessment: assessment).call(judgment_session:)
        record_and_apply(rating:, assessment:)
      end

      def record_and_apply(rating:, assessment:)
        Rating.transaction(requires_new: true) do
          recorded_assessment = RatingQualityAssessment.record!(rating:, assessment:)
          raise ActiveRecord::Rollback unless rating.apply_quality_assessment!(assessment: recorded_assessment)

          recorded_assessment
        end
      end

      def ensure_current!(rating_film, rating)
        raise Errors::QualityAssessmentFailed.new(reason: :stale_rating) unless rating_film.ratings.maximum(:id) == rating.id
      end
    end
  end
end
