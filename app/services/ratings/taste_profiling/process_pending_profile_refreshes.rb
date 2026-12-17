module Ratings
  module TasteProfiling
    class ProcessPendingProfileRefreshes
      def self.call(job_id:, client: Rails.application.config.x.openai_client)
        revisions, failures = {}, {}
        TasteProfileRefreshRequest.find_each do |request|
          user_id = request.user_id
          revision = ProcessProfileRefresh.call(user_id:, request:, job_id:, client:)
          revisions[user_id] = revision&.id
        rescue Identity::Errors::Unavailable
          next
        rescue Errors::TasteProfileRefreshFailed => error
          failures[user_id] = error.reason
        end

        { revisions:, failures: }
      end
    end
  end
end
