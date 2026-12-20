module Ratings
  class RefreshTasteProfileJob < ApplicationJob
    include GoodJob::ActiveJobExtensions::Concurrency

    queue_as :ratings_assessment
    good_job_concurrency_rule enqueue_limit: 1, apply_label: true,
      label: -> { "ratings-profile-refresh-#{arguments.second.fetch(:manual) ? 'manual' : 'system'}-#{arguments.first}" }
    good_job_concurrency_rule perform_limit: 1, apply_label: true,
      label: -> { "ratings-profile-refresh-user-#{arguments.first}" }

    def self.enqueue!(user_id:, manual: false)
      job = new(user_id, manual:)
      return :queued if job.enqueue
      raise job.enqueue_error if job.enqueue_error.present?

      :already_queued
    end

    def perform(user_id, manual:)
      TasteProfiling::RefreshOwnTasteProfile.authorize!(user_id:) if manual
      request = TasteProfileRefreshRequest.find_by(user_id:)
      if request.present?
        OpenTelemetry::Trace.current_span.set_attribute("profile_refresh.generation", request.generation)
        request.begin_processing!(job_id:)
      end
      TasteProfiling::RefreshTasteProfile.call(user_id:)
      request&.acknowledge!
    rescue Errors::TasteProfileRefreshFailed => error
      raise unless error.reason == :stale_inputs

      ActivityMonitoring.current_operation_span&.set_outcome(ActivityMonitoring::AssessmentOutcomes::SUPERSEDED)
    rescue Identity::Errors::SuperuserRequired, Identity::Errors::Unavailable
      nil
    ensure
      request&.finish_processing!(job_id:)
    end
  end
end
