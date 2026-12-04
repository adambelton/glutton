module Library
  module CollectionManagement
    class BrowseFilmCollection
      PAGE_SIZE = 24
      RATING_FILTERS = [ *Ratings::Rating::Values::ALL, Ratings::RatingFilm::NOT_RATED ].freeze

      module Views
        WATCHLIST = "watchlist".freeze
        WATCHED = "watched".freeze
        ALL = [ WATCHLIST, WATCHED ].freeze
      end

      def self.entries_by_film(user_id:, film_ids:)
        LibraryFilm.where(user_id:, film_id: film_ids).index_by(&:film_id)
      end

      def self.call(user_id:, view:, page:, ratings: [], title_query: "")
        user = Identity::User.find_by(id: user_id)
        raise Identity::Errors::Unavailable unless user&.active?

        library_films = case view
        when Views::WATCHLIST then LibraryFilm.watchlist.order(created_at: :desc, id: :desc)
        when Views::WATCHED then LibraryFilm.watched.order(watched_at: :desc, id: :desc)
        else raise ArgumentError, "Unknown Library view"
        end
        library_films = library_films.where(user_id: user.id)
        library_films = library_films.where(film_id: Registry::Film.matching_title(title_query).select(:id)) if title_query.present?
        if ratings.present?
          rating_films = Ratings::RatingFilm.where(user_id: user.id)
          matching = rating_films.joins(:ratings).merge(Ratings::Rating.current.where(value: ratings - [ Ratings::RatingFilm::NOT_RATED ]))
          filtered = library_films.where(film_id: matching.select(:film_id))
          if ratings.include?(Ratings::RatingFilm::NOT_RATED)
            filtered = filtered.or(library_films.where.not(film_id: rating_films.rated.select(:film_id)))
          end
          library_films = filtered
        end
        collection = library_films.preload(:film, rated_rating_film: :current_rating)
        CountedPage.load(collection, number: page, page_size: PAGE_SIZE)
      end
    end
  end
end
