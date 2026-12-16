module Ratings
  module TasteProfiling
    class ProcessProfileRefreshes
      def self.call(user_id: nil, client: Rails.application.config.x.openai_client, job_id: nil)
        return refresh_viewer(user_id, client, job_id) if user_id.present?

        revisions, failures = {}, {}
        TasteProfileRefreshRequest.find_each do |request|
          viewer_id = request.user_id
          revision = refresh(user_id: viewer_id, request:, client:, job_id:)
          revisions[viewer_id] = revision&.id
        rescue Identity::Errors::Unavailable
          request.acknowledge!
        rescue Errors::TasteProfileRefreshFailed => error
          failures[viewer_id] = error.reason
        end

        { revisions:, failures: }
      end

      def self.refresh_viewer(user_id, client, job_id)
        request = TasteProfileRefreshRequest.find_by(user_id:)
        revision = refresh(user_id:, request:, client:, job_id:)
        { revisions: { user_id => revision&.id }, failures: {} }
      rescue Identity::Errors::Unavailable
        request&.acknowledge!
        { revisions: {}, failures: {} }
      rescue Errors::TasteProfileRefreshFailed => error
        { revisions: {}, failures: { user_id => error.reason } }
      end
      private_class_method :refresh_viewer

      def self.refresh(user_id:, request:, client:, job_id:)
        track_processing = request.present? && job_id.present?
        request.begin_processing!(job_id:) if track_processing
        revision = RefreshTasteProfile.call(user_id:, client:)
        request&.acknowledge!
        revision
      ensure
        request.finish_processing!(job_id:) if track_processing
      end
      private_class_method :refresh
    end
  end
end
