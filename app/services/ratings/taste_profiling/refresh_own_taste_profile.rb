module Ratings
  module TasteProfiling
    class RefreshOwnTasteProfile
      def self.enqueue!(user_id:)
        authorize!(user_id:)
        job = RefreshTasteProfilesJob.new(user_id)
        return :queued if job.enqueue
        raise job.enqueue_error if job.enqueue_error.present?

        :already_queued
      end

      def self.call(user_id:, job_id:, client: Rails.application.config.x.openai_client)
        authorize!(user_id:)
        request = TasteProfileRefreshRequest.find_by(user_id:)
        revision = ProcessProfileRefresh.call(user_id:, request:, job_id:, client:)
        { revisions: { user_id => revision&.id }, failures: {} }
      rescue Identity::Errors::SuperuserRequired, Identity::Errors::Unavailable
        { revisions: {}, failures: {} }
      rescue Errors::TasteProfileRefreshFailed => error
        { revisions: {}, failures: { user_id => error.reason } }
      end

      def self.authorize!(user_id:)
        user = Identity::User.find_by(id: user_id)
        raise Identity::Errors::SuperuserRequired unless user&.active? && user.superuser?
      end
      private_class_method :authorize!
    end
  end
end
