module Foundation
  class EnqueuePostDeployJobs
    ENQUEUERS = {
      glutton_profile_refreshes_requested: "Ratings::TasteProfiling::RequestPolicyRefreshes",
      rating_assessment_jobs_queued: "Ratings::QualityScoring::EnqueueRatingQualityReassessments"
    }.freeze

    def self.call(expected_commit:, deployed_commit:)
      unless expected_commit.to_s.match?(/\A[0-9a-f]{40}\z/) && expected_commit == deployed_commit
        raise ArgumentError, "The running release does not match the requested commit"
      end
      pending_migrations = ActiveRecord::Base.connection_pool.migration_context.open.pending_migrations
      if pending_migrations.any?
        raise ActiveRecord::PendingMigrationError.new(pending_migrations:)
      end

      PostDeployRun.transaction(requires_new: true) do
        run = PostDeployRun.create_or_find_by!(commit_sha: expected_commit)
        run.check_once! do
          ENQUEUERS.transform_values { |enqueuer| enqueuer.constantize.enqueue! }
        end
      end
    end
  end
end
