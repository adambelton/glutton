module Ratings
  module CandidateSelection
    class FindCatalogueCandidates
      def self.film_ids(user:, limit:, excluding_film_ids: [], offset: 0)
        existing_film_ids = RatingFilm.where(user:).select(:film_id)
        films = Registry::Film.excluding_ids(existing_film_ids)
        Registry::CatalogueQueries::FilmIdsByTmdbVoteCount.call(films:, excluding_ids: excluding_film_ids, limit:, offset:)
      end
    end
  end
end
