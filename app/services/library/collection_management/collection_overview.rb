module Library
  module CollectionManagement
    class CollectionOverview
      Overview = Data.define(:watchlist, :watchlist_count, :watched_count, :watched_ratings, :watched_not_rated)

      def self.call(user_id:, film_ratings:, watchlist_limit:, not_rated_limit:)
        films = LibraryFilm.where(user_id:)
        watchlist = films.watchlist
        watched = films.watched.joins("LEFT JOIN (#{film_ratings.to_sql}) AS current_viewer_ratings " \
          "ON current_viewer_ratings.film_id = library_films.film_id")
        watched_ratings = watched.group("current_viewer_ratings.value").count

        Overview.new(
          watchlist: watchlist.order(created_at: :desc, id: :desc).limit(watchlist_limit).includes(:film).map(&:film),
          watchlist_count: watchlist.count,
          watched_count: watched_ratings.values.sum,
          watched_ratings:,
          watched_not_rated: watched.where("current_viewer_ratings.film_id IS NULL").order(watched_at: :desc, id: :desc)
            .limit(not_rated_limit).includes(:film).map(&:film)
        )
      end
    end
  end
end
