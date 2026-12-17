module Ratings
  class RefreshTasteProfilesJob < ApplicationJob
    include GoodJob::ActiveJobExtensions::Concurrency

    BULK_SWEEP_LABEL = "ratings-profile-refresh-scheduled".freeze

    queue_as :ratings_assessment
    self.good_job_labels = [ -> { BULK_SWEEP_LABEL if arguments.empty? } ]
    good_job_concurrency_rule total_limit: 1, apply_label: true,
      label: -> { "ratings-profile-refresh-user-#{arguments.first}" if arguments.any? }
    good_job_concurrency_rule perform_limit: 1, apply_label: true, label: "ratings-profile-refresh"

    def self.enqueue_sweep!
      # Coalescing is optional. Running or delayed work cannot cover an immediate sweep.
      if GoodJob::Job.job_class(name).labeled(BULK_SWEEP_LABEL).unfinished.only_scheduled
          .advisory_unlocked.where(locked_by_id: nil).exists?
        return :already_queued
      end

      sweep = new
      return :queued if sweep.enqueue

      raise sweep.enqueue_error || ActiveJob::EnqueueError.new("Could not enqueue a profile refresh sweep")
    end

    def perform(user_id = nil)
      if user_id.present?
        user = Identity::User.find_by(id: user_id)
        return unless user&.active? && user.superuser?
      end

      failures = TasteProfiling::ProcessProfileRefreshes.call(user_id:, job_id:).fetch(:failures)
      if failures.present?
        Rails.logger.warn("Ratings taste profile refresh failures: #{failures.values.tally}")
      end
    end
  end
end
