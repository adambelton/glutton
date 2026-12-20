module Ratings
  module QualityScoring
    class ScoreRatingQualities
      TRACE_NAME = "assess-rating-qualities".freeze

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
          ActivityMonitoring.current_operation_span&.set_outcome(ActivityMonitoring::AssessmentOutcomes::ALREADY_ASSESSED)
          return
        end

        journal_evidence = rating.journal_evidence_for_reassessment(journal_policy: @journal_policy, profile_policy: @profile_policy)
        qualities = journal_evidence&.fetch("qualities") || rating_film.accepted_quality_definitions
        if qualities.empty?
          ActivityMonitoring.current_operation_span&.set_outcome(ActivityMonitoring::AssessmentOutcomes::NO_QUALITIES)
          return
        end

        notes = rating.notes.present? ? { rating.id.to_s => rating.notes } : {}
        judgment_session = EvidenceJudgmentSession.new(user: rating_film.user)
        attributes = {
          ActivityMonitoring::Attributes::RATING_ID => rating.id,
          ActivityMonitoring::Attributes::AI_BUSINESS_OPERATION_ID => judgment_session.business_operation_id,
          "ratings.notes.count" => notes.size, "ratings.qualities.count" => qualities.size
        }
        supersession = nil
        assessment = ActivityMonitoring.trace_operation(TRACE_NAME, attributes:) do |operation_span|
          span = OpenTelemetry::Trace.current_span
          trace_id = span.context.hex_trace_id if span.context.valid?
          assessment = assess_and_record(rating:, notes:, qualities:, profile_revision:, trace_id:, journal_evidence:, judgment_session:)
          operation_span&.set_outcome(assessment_outcome(assessment))
          span.set_attribute(ActivityMonitoring::Attributes::RATING_QUALITY_ASSESSMENT_ID, assessment.id) if assessment.present?
          assessment
        rescue Errors::QualityAssessmentFailed => error
          raise unless error.reason == :stale_rating

          operation_span&.set_outcome(ActivityMonitoring::AssessmentOutcomes::SUPERSEDED)
          supersession = error
          nil
        end
        # Finish the scoring span before handing supersession back to the job.
        raise supersession if supersession.present?

        ActivityMonitoring.current_operation_span&.set_outcome(assessment_outcome(assessment))
        assessment
      end

      private

      def assessment_outcome(assessment)
        assessment.present? ? ActivityMonitoring::AssessmentOutcomes::ASSESSED : ActivityMonitoring::AssessmentOutcomes::SUPERSEDED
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
