module Ratings
  class ReassessRatingQualitiesJob < ApplicationJob
    OPERATION_NAME = "reassess rating".freeze
    private_constant :OPERATION_NAME

    include GoodJob::ActiveJobExtensions::Concurrency
    include GoodJob::ActiveJobExtensions::InterruptErrors

    queue_as :ratings_assessment
    self.enqueue_after_transaction_commit = false

    good_job_concurrency_rule perform_limit: 1, apply_label: true,
      label: -> { "ratings-reassessment:#{arguments.first}" }

    def self.enqueue!(user_id:, profile_revision_id:)
      perform_later(user_id, profile_revision_id) || raise(ActiveJob::EnqueueError, "Could not enqueue Ratings reassessment")
    end

    def perform(user_id, profile_revision_id)
      ActivityMonitoring.record_metadata(profile_revision_id: profile_revision_id)
      request = RatingQualityReassessmentRequest.find_by(user_id:, taste_profile_revision_id: profile_revision_id)
      return unless request.present?

      if request.user.active?
        Rating.current.joins(:rating_film).where(rating_films: { user_id: }).find_each do |rating|
          break unless request.pending?

          ActivityMonitoring.operation(OPERATION_NAME, rating_id: rating.id, profile_revision_id:) { reassess(rating) }
        end
      end
      request.acknowledge!
    end

    private

    def reassess(rating)
      QualityScoring::ScoreRatingQualities.call(rating_id: rating.id)
    rescue Errors::QualityAssessmentFailed => error
      raise unless error.reason == :stale_rating
      ActivityMonitoring.record_outcome(ActivityMonitoring::BusinessOutcomes::SUPERSEDED)
    rescue ActiveRecord::RecordNotFound
      raise if Rating.exists?(rating.id)
      ActivityMonitoring.record_outcome(ActivityMonitoring::BusinessOutcomes::REMOVED)
    end
  end
end
