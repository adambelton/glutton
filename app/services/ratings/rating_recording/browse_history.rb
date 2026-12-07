module Ratings
  module RatingRecording
    class BrowseHistory
      PAGE_SIZE = 10
      PREVIEW_SIZE = 3
      FILTERS = %w[all ratings dismissals].freeze
      Page = Data.define(:entries, :number, :total_pages, :filter, :rated_count, :dismissed_count)
      Entry = Data.define(:film, :value, :has_notes, :action, :occurred_at, :rating_id, :profile_changes, :assessment_state)

      def self.find_film(user_id:, film_id:)
        owned = RatingFilm.where(user_id:, film_id:)
        owned.rated.or(owned.dismissed).includes(:film, :current_rating).first || raise(Errors::FilmUnavailable)
      end

      def self.call(user_id:, page:, filter:, with_profile_changes: false)
        rating_films = RatingFilm.where(user_id:)
        history = history_scope(rating_films, filter:)
        total_pages = [ history.count.ceildiv(PAGE_SIZE), 1 ].max
        rows = page <= total_pages ? history_rows(history, limit: PAGE_SIZE, offset: (page - 1) * PAGE_SIZE) : []
        Page.new(entries: entries_for(rows, user_id:, with_profile_changes:), number: page, total_pages:, filter:,
          rated_count: rating_films.rated.count, dismissed_count: rating_films.dismissed.count)
      end

      def self.recent(user_id:, with_profile_changes: false)
        history = history_scope(RatingFilm.where(user_id:), filter: "all")
        rows = history_rows(history, limit: PREVIEW_SIZE)
        entries_for(rows, user_id:, with_profile_changes:)
      end

      def self.history_scope(rating_films, filter:)
        ratings = Rating.where(rating_film_id: rating_films.select(:id)).joins(:rating_film).select(<<~SQL)
          rating_films.film_id, ratings.id AS activity_id, ratings.value, ratings.notes IS NOT NULL AS has_notes,
          ratings.created_at AS occurred_at,
          CASE WHEN EXISTS (
            SELECT 1 FROM ratings AS earlier
            WHERE earlier.rating_film_id = ratings.rating_film_id AND earlier.id < ratings.id
          ) THEN 'revised' ELSE 'rated' END AS action
        SQL
        dismissals = rating_films.dismissed.select(<<~SQL)
          film_id, id AS activity_id, NULL AS value, FALSE AS has_notes, COALESCE(dismissed_at, updated_at) AS occurred_at,
          'dismissed' AS action
        SQL
        source = case filter
        when "ratings" then ratings.to_sql
        when "dismissals" then dismissals.to_sql
        when "all" then "#{ratings.to_sql} UNION ALL #{dismissals.to_sql}"
        end
        RatingFilm.from("(#{source}) AS rating_history")
      end

      def self.history_rows(history, limit:, offset: 0)
        rows = history.select("rating_history.*").order(Arel.sql("occurred_at DESC, activity_id DESC, action ASC"))
          .limit(limit).offset(offset)
        RatingFilm.with_connection { |connection| connection.select_all(rows.arel).to_a }
      end

      def self.entries_for(rows, user_id:, with_profile_changes:)
        films = Registry::CatalogueQueries::BrowseCatalogue.films_for_ids(film_ids: rows.pluck("film_id")).index_by(&:id)
        rating_ids = if with_profile_changes
          rows.filter_map { |row| row.fetch("activity_id") if row.fetch("value").present? }
        else
          []
        end
        movements = QualityScoring::RatingQualityChanges.for_ratings(user_id:, rating_ids:)
        assessment_states = QualityScoring::AssessmentJobs.states_for(rating_ids)
        rows.map do |row|
          rating_id = (row.fetch("activity_id") if row.fetch("value").present?)
          Entry.new(film: films.fetch(row.fetch("film_id")), value: row.fetch("value"), has_notes: row.fetch("has_notes"),
            action: row.fetch("action"), occurred_at: row.fetch("occurred_at"), rating_id:, profile_changes: movements[rating_id], assessment_state: assessment_states[rating_id])
        end
      end
      private_class_method :history_scope, :history_rows, :entries_for
    end
  end
end
