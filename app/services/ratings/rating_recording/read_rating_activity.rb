module Ratings
  module RatingRecording
    class ReadRatingActivity
      def initialize(viewer:)
        @viewer = viewer
      end

      def recent_history
        @recent_history ||= BrowseHistory.recent(user_id: @viewer.id, with_profile_changes: @viewer.can_view_account?)
      end

      def call(since:)
        if @viewer.can_view_account?
          rating_ids = recent_history.filter_map(&:rating_id)
          { recent_history:, feedback: TasteProfiling::ReadRatingFeedback.call(user_id: @viewer.id, since:, rating_ids:) }
        else
          { recent_history:, rated_count: RatingFilm.rated.where(user_id: @viewer.id).count }
        end
      end
    end
  end
end
