module Ratings
  module TasteProfiling
    class ReadRatingFeedback
      def self.call(user_id:, since:, rating_ids:)
        new(user_id:, since:).call(rating_ids:)
      end

      def initialize(user_id:, since:)
        @user_id, @since = user_id, since
      end

      def call(rating_ids:)
        status = summary_status
        if status.fetch(:summary_state) == :refreshed
          status.merge!(ViewTasteProfile.summary_preview(user_id: @user_id))
        end
        status.merge(QualityScoring::FlowQualityActivity.call(user_id: @user_id, since: @since, rating_ids:))
      end

      private

      def summary_status
        request = TasteProfileRefreshRequest.find_by(user_id: @user_id)
        return { summary_state: :running } if request&.processing?
        if request.present?
          return { summary_state: :queued, next_summary_check: next_summary_check }
        end

        if @since.present? && TasteProfileRevision.joins(:taste_profile).where(taste_profiles: { user_id: @user_id }, created_at: @since..).exists?
          { summary_state: :refreshed }
        else
          { summary_state: nil }
        end
      end

      def next_summary_check
        return unless GoodJob.configuration.enable_cron?

        schedule = GoodJob::CronEntry.find(:ratings_taste_profile_refresh)
        schedule.next_at if schedule.enabled?
      end
    end
  end
end
