module Views
  module Dashboard
    class Overview < Data.define(:profile, :preference_evidence, :recommendations, :recommendation_stats, :activity,
      :member_since, :rated_count, :observation_count, :ratings_preview, :library, :catalogue, :member_count)
      COLLECTION_PREVIEW_SIZE = 3
      POSTER_PREVIEW_SIZE = 5
      ACTIVITY_LIMIT = 5
      Activity = Data.define(:film, :action, :occurred_at)

      def self.for(viewer:)
        ratings = ::Ratings::Rating.current_for_user(viewer.id)
        film_ratings = ratings.film_values
        library = ::Library::CollectionManagement::CollectionOverview.call(user_id: viewer.id, film_ratings:,
          watchlist_limit: COLLECTION_PREVIEW_SIZE, not_rated_limit: POSTER_PREVIEW_SIZE)
        catalogue = ::Registry::CatalogueQueries::CatalogueOverview.call(limit: COLLECTION_PREVIEW_SIZE)
        can_view_account = viewer.can_view_account?
        profile = ::Ratings::TasteProfiling::ViewTasteProfile.preview(user_id: viewer.id) if can_view_account
        preference_evidence = ::Ratings::QualityScoring::CountPreferenceEvidence.call(user_id: viewer.id) if can_view_account
        recommendations = ::Recommendations::CandidateSelection::FindRecommendationCandidates.preview(user: viewer, limit: POSTER_PREVIEW_SIZE)

        new(profile:, preference_evidence:, recommendations:, activity: recent_activity(user_id: viewer.id),
          recommendation_stats: ::Recommendations::ResponseSummary.call(user_id: viewer.id, film_ratings:),
          member_since: (viewer.created_at if can_view_account), rated_count: ratings.count, observation_count: ratings.with_notes.count,
          ratings_preview: ratings_preview(viewer:, watched_films: library.watched_not_rated),
          library:, catalogue:, member_count: ::Identity::UserRegistered.count)
      end

      def self.ratings_preview(viewer:, watched_films:)
        limit = POSTER_PREVIEW_SIZE - watched_films.size
        return watched_films unless limit.positive?

        film_ids = ::Ratings::CandidateSelection::PreviewCandidates.film_ids(user: viewer, limit:, excluding_film_ids: watched_films.map(&:id))
        films = films_by_id(film_ids)
        watched_films + film_ids.filter_map { |film_id| films[film_id] }
      end

      def self.recent_activity(user_id:)
        changes = ::Library::CollectionManagement::RecentChanges.call(user_id:, limit: ACTIVITY_LIMIT)
        films = films_by_id(changes.map(&:film_id))
        changes.filter_map do |change|
          film = films[change.film_id]
          next unless film.present?

          Activity.new(film:, action: change.action, occurred_at: change.occurred_at)
        end
      end

      def self.films_by_id(film_ids)
        ::Registry::CatalogueQueries::BrowseCatalogue.films_for_ids(film_ids:).index_by(&:id)
      end
      private_class_method :ratings_preview, :recent_activity, :films_by_id
    end
  end
end
