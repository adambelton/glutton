module Ratings
  module CandidateSelection
    class BrowseInitialRatingFilms
      BATCH_SIZE = 24
      CataloguePage = Data.define(:films, :number, :next_number)

      def self.call(user:, page:)
        ids = FindCatalogueCandidates.film_ids(user:, limit: BATCH_SIZE + 1, offset: (page - 1) * BATCH_SIZE)
        page_ids = ids.first(BATCH_SIZE)
        films_by_id = Registry::CatalogueQueries::BrowseCatalogue.films_for_ids(film_ids: page_ids).index_by(&:id)
        films = page_ids.filter_map { |id| films_by_id[id] }
        CataloguePage.new(films:, number: page, next_number: (page + 1 if ids.size > BATCH_SIZE))
      end
    end
  end
end
