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
        scores = ::Ratings::RatingQuality.current_rating_qualities_for_user(user_id: user.id).pluck(:rating_id, :quality_id, :score)
        assessed_film_count = scores.map(&:first).uniq.size
        recommendations = RecommendationFilm.where(user:)
        scores_by_quality = scores.each_with_object(Hash.new(0)) do |(_, quality_id, score), totals|
          totals[quality_id] += score
        end

        selected_ids = include_queued ? recommendations.eligible.in_queue_order.limit(limit).pluck(:film_id) : []
        remaining = limit - selected_ids.size
        if remaining.positive? && Eligibility.enough_assessed_films?(count: assessed_film_count)
          eligible_films = Registry::Film.excluding_ids(recommendations.select(:film_id))
          eligible_films = eligible_films.excluding_ids(excluding_film_id) if excluding_film_id.present?
          selected_ids += rank_eligible(eligible_films, scores_by_quality:, limit: remaining)
        end
        matches = build_matches(selected_ids, scores:, scores_by_quality:)
        Ranking.new(assessed_film_count:, minimum_assessed_films: Eligibility::MINIMUM_ASSESSED_FILMS, matches:)
      end

      def self.rank_eligible(eligible_films, scores_by_quality:, limit:)
        film_ids = eligible_films.pluck(:id)
        return [] if film_ids.empty?

        quality_ids_by_film = Registry::CatalogueQueries::FilmQualityMembership.ids_by_film(film_ids: eligible_films.select(:id),
          quality_ids: scores_by_quality.keys)
        RankFilms.call(film_ids:, quality_ids_by_film:, scores_by_quality:, limit:)
      end

      def self.build_matches(selected_ids, scores:, scores_by_quality:)
        films = Registry::CatalogueQueries::BrowseCatalogue.films_for_ids(film_ids: selected_ids).index_by(&:id)
        qualities = Registry::CatalogueQueries::FilmQualityMembership.ids_by_film(film_ids: selected_ids)
        selected_ids.filter_map do |film_id|
          film = films[film_id]
          next unless film.present?

          quality_ids = qualities.fetch(film_id, [])
          candidate = RankFilms.candidate(film_id:, quality_ids:, scores_by_quality:)
          Match.new(candidate:, film:, match_percentage: CalculateRecommendationMatch.call(quality_ids:, rating_scores: scores, points: candidate.score))
        end
      end

      private_class_method :ranked, :rank_eligible, :build_matches
    end
  end
end
