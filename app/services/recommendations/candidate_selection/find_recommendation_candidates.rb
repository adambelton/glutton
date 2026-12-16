module Recommendations
  module CandidateSelection
    class FindRecommendationCandidates
      Result = Data.define(:assessed_film_count, :minimum_assessed_films, :candidate, :film, :match_percentage) do
        def unlocked?
          assessed_film_count >= minimum_assessed_films
        end
      end
      Match = Data.define(:candidate, :film, :match_percentage)
      Ranking = Data.define(:assessed_film_count, :minimum_assessed_films, :matches) do
        def unlocked?
          matches.any? || assessed_film_count >= minimum_assessed_films
        end
      end

      def self.call(user:, excluding_film_id: nil)
        ranking = ranked(user:, limit: 1, excluding_film_id:)
        match = ranking.matches.first
        Result.new(assessed_film_count: ranking.assessed_film_count, minimum_assessed_films: ranking.minimum_assessed_films,
          candidate: match&.candidate, film: match&.film, match_percentage: match&.match_percentage)
      end

      def self.preview(user:, limit:)
        ranked(user:, limit:, include_queued: true)
      end

      def self.ranked(user:, limit:, include_queued: false, excluding_film_id: nil)
        match_calculation = CalculateRecommendationMatch.for_user(user_id: user.id)
        assessed_film_count = match_calculation.assessed_film_count
        recommendations = RecommendationFilm.where(user:)

        queued_ids = include_queued ? recommendations.eligible.in_queue_order.limit(limit).pluck(:film_id) : []
        candidates = score_queued(queued_ids, match_calculation:)
        remaining = limit - candidates.size
        if remaining.positive? && Eligibility.enough_assessed_films?(count: assessed_film_count)
          eligible_films = Registry::Film.excluding_ids(recommendations.select(:film_id))
          eligible_films = eligible_films.excluding_ids(excluding_film_id) if excluding_film_id.present?
          candidates += rank_eligible(eligible_films, match_calculation:, limit: remaining)
        end
        matches = build_matches(candidates)
        Ranking.new(assessed_film_count:, minimum_assessed_films: Eligibility::MINIMUM_ASSESSED_FILMS, matches:)
      end

      def self.score_queued(film_ids, match_calculation:)
        return [] if film_ids.empty?

        qualities = Registry::CatalogueQueries::FilmQualityMembership.ids_by_film(film_ids:)
        film_ids.map { |film_id| match_calculation.candidate(film_id:, quality_ids: qualities.fetch(film_id, [])) }
      end

      def self.rank_eligible(eligible_films, match_calculation:, limit:)
        film_ids = eligible_films.pluck(:id)
        return [] if film_ids.empty?

        quality_ids_by_film = Registry::CatalogueQueries::FilmQualityMembership.ids_by_film(film_ids: eligible_films.select(:id))
        RankFilms.call(film_ids:, quality_ids_by_film:, match_calculation:, limit:)
      end

      def self.build_matches(candidates)
        film_ids = candidates.map(&:film_id)
        films = Registry::CatalogueQueries::BrowseCatalogue.films_for_ids(film_ids:).index_by(&:id)
        candidates.filter_map do |candidate|
          film = films[candidate.film_id]
          Match.new(candidate:, film:, match_percentage: candidate.match_percentage) if film.present?
        end
      end

      private_class_method :ranked, :score_queued, :rank_eligible, :build_matches
    end
  end
end
