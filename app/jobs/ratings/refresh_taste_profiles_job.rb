module Ratings
  class RefreshTasteProfilesJob < ApplicationJob
    include GoodJob::ActiveJobExtensions::Concurrency

    BULK_SWEEP_LABEL = "ratings-profile-refresh-scheduled".freeze

    queue_as :ratings_assessment
    around_enqueue :serialize_bulk_enqueue, if: -> { arguments.empty? && self.class.queue_adapter.is_a?(GoodJob::Adapter) }
    good_job_concurrency_rule total_limit: 1, apply_label: true,
      label: -> { "ratings-profile-refresh-user-#{arguments.first}" if arguments.any? }
    good_job_concurrency_rule enqueue_limit: 1, apply_label: true,
      label: -> { BULK_SWEEP_LABEL if arguments.empty? }
    good_job_concurrency_rule perform_limit: 1, apply_label: true, label: "ratings-profile-refresh"

    def self.enqueue_sweep!
      sweep = new
      return :queued if sweep.enqueue

      raise sweep.enqueue_error if sweep.enqueue_error.present?

      :already_queued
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

    private

    def serialize_bulk_enqueue(&enqueue)
      # Keep the shared bulk limit check and durable queue insert under the same lock.
      GoodJob::Job.transaction do
        GoodJob::Job.advisory_lock_key("label:#{BULK_SWEEP_LABEL}", function: "pg_advisory_xact_lock", &enqueue)
      end
    end
  end
end
