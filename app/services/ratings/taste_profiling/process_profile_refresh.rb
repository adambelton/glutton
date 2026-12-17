module Ratings
  module TasteProfiling
    class ProcessProfileRefresh
      def self.call(user_id:, request:, job_id:, client:)
        request&.begin_processing!(job_id:)
        revision = RefreshTasteProfile.call(user_id:, client:)
        request&.acknowledge!
        revision
      rescue Identity::Errors::Unavailable
        request&.acknowledge!
        raise
      ensure
        request&.finish_processing!(job_id:)
      end
    end
  end
end
