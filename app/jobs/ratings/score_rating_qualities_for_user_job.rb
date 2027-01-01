module Ratings
  class ScoreRatingQualitiesForUserJob < ApplicationJob
    OPERATION_NAME = "score rating for user".freeze
    private_constant :OPERATION_NAME

    include GoodJob::ActiveJobExtensions::Concurrency
    include GoodJob::ActiveJobExtensions::InterruptErrors

    queue_as :ratings
    self.enqueue_after_transaction_commit = false

    good_job_concurrency_rule perform_limit: 1, apply_label: true,
      label: -> { "ratings-scoring-user:#{arguments.first}" }

    def self.enqueue!(user_id:, profile_revision_id:)
      perform_later(user_id, profile_revision_id) || raise(ActiveJob::EnqueueError, "Could not enqueue user rating scoring")
    end

    def perform(user_id, profile_revision_id)
      ActivityMonitoring.record_metadata(profile_revision_id: profile_revision_id)
      request = RatingQualityScoringRequest.find_by(user_id:, taste_profile_revision_id: profile_revision_id)
      return unless request.present?

      if request.user.active?
        Rating.current.joins(:rating_film).where(rating_films: { user_id: }).find_each do |rating|
          break unless request.pending?

          ActivityMonitoring.operation(OPERATION_NAME, rating_id: rating.id, profile_revision_id:) { score(rating) }
        end
      end
      request.acknowledge!
    end

    private

    def score(rating)
      QualityScoring::ScoreRatingQualities.call(rating_id: rating.id)
    rescue Errors::QualityAssessmentFailed => error
      raise unless error.reason == :stale_rating
      ActivityMonitoring.superseded
    rescue ActiveRecord::RecordNotFound
      raise if Rating.exists?(rating.id)
      ActivityMonitoring.removed
    end
  end
end
