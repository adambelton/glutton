module Ratings
  module QualityScoring
    class ScoreRatingQualities
      OPERATION_NAME = "score-rating-qualities".freeze
      private_constant :OPERATION_NAME

      def self.call(rating_id:, context: nil)
        Rating.with_connection do |connection|
          # Single-rating and profile-publication jobs can score the same rating.
          # A session lock serializes them without a transaction around provider I/O.
          key = ActiveRecord::Relation::QueryAttribute.new("lock_key", "ratings.quality_scoring:#{rating_id}", ActiveRecord::Type::String.new)
          connection.exec_query("SELECT pg_advisory_lock(hashtextextended($1, 0))::text", "Rating assessment lock", [ key ])
          begin
            Rating.uncached { new(rating_id:, context:).call }
          ensure
            connection.exec_query("SELECT pg_advisory_unlock(hashtextextended($1, 0))", "Rating assessment unlock", [ key ])
          end
        end
      end

      def initialize(rating_id:, context:)
        @rating_id, @context = rating_id, context
      end

      def call
        rating = Rating.find(@rating_id)
        lineage = rating.rating_film
        unless lineage.user.active? && lineage.ratings.maximum(:id) == rating.id
          raise Errors::QualityAssessmentFailed.new(reason: :stale_rating)
        end

        definitions = lineage.accepted_quality_definitions
        if definitions.empty?
          ActivityMonitoring.no_qualities
          return
        end

        revision = TasteProfile.find_by(user_id: lineage.user_id)&.current_revision
        expected_head = rating.current_rating_quality_set_id
        scoring_version = RatingQualityScores::VERSION
        operation_id = SecureRandom.uuid
        set = ActivityMonitoring.operation(OPERATION_NAME, rating_id: rating.id, business_operation_id: operation_id,
          note_count: rating.notes.present? ? 1 : 0, quality_count: definitions.size, expected_failure: method(:expected_outcome)) do |operation|
          assessment = AssessRatingQualities.new(rating:, film_quality_set: lineage.film.current_film_quality_set,
            definitions:, revision:, obtain_journal_judgment: ObtainJournalJudgment.new(rating:),
            obtain_profile_judgments: ObtainProfileJudgments.new(rating:, revision:)).call(context: @context, operation_id:)
          operation.record_metadata(rating_quality_assessment_id: assessment.id)
          accepted = AcceptRatingQualityScores.call(rating:, assessment:, expected_head:, scoring_version:)
          operation.record_metadata(rating_quality_set_id: accepted.id) if accepted.present?
          operation.record_outcome(assessment_outcome(accepted, expected_head))
          accepted
        end
        ActivityMonitoring.record_outcome(assessment_outcome(set, expected_head))
        set
      end

      private

      def expected_outcome(error)
        ActivityMonitoring::BusinessOutcomes::SUPERSEDED if error.is_a?(Errors::QualityAssessmentFailed) && %i[stale_rating stale_inputs].include?(error.reason)
      end

      def assessment_outcome(set, expected_head)
        return ActivityMonitoring::BusinessOutcomes::SUPERSEDED unless set.present?
        return ActivityMonitoring::BusinessOutcomes::ALREADY_ASSESSED if set.id == expected_head

        ActivityMonitoring::BusinessOutcomes::ASSESSED
      end
    end
  end
end
