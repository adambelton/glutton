module Ratings
  class DispatchPendingProfileRefreshesJob < ApplicationJob
    queue_as :ratings_assessment

    def perform
      TasteProfiling::DispatchPendingProfileRefreshes.enqueue!
    end
  end
end
