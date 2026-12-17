module Ratings
  module TasteProfiling
    class DispatchPendingProfileRefreshes
      def self.enqueue!
        TasteProfileRefreshRequest.includes(:user).find_each do |request|
          RefreshTasteProfileJob.enqueue!(user_id: request.user_id) if request.user&.active?
        end
      end
    end
  end
end
