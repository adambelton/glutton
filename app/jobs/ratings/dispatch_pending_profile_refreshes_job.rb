module Ratings
  class DispatchPendingProfileRefreshesJob < ApplicationJob
    queue_as :ratings

    def perform
      TasteProfiling::DispatchPendingProfileRefreshes.enqueue!
    end
  end
end
