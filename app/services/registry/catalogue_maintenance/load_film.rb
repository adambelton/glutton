module Registry
  module CatalogueMaintenance
    class LoadFilm
      def self.call(tmdb_id:,
        tmdb_client: Sources::TmdbClient, wikidata_client: Sources::WikidataClient, wikipedia_client: Sources::WikipediaClient)
        new(tmdb_id:, tmdb_client:, wikidata_client:, wikipedia_client:).call
      end

      def initialize(tmdb_id:, tmdb_client:, wikidata_client:, wikipedia_client:)
        @tmdb_id = tmdb_id
        @tmdb_client, @wikidata_client, @wikipedia_client = tmdb_client, wikidata_client, wikipedia_client
      end

      def call
        raise Errors::InvalidFilmLoad.new(reason: :open_transaction) if Film.connection.transaction_open?

        film = ImportFilm.call(tmdb_id: @tmdb_id, tmdb_client: @tmdb_client,
          wikidata_client: @wikidata_client, wikipedia_client: @wikipedia_client)
        unless film.has_source_context?
          return { film:, film_quality_set: nil, film_qualities: [], film_quality_assessment: nil, warnings: [ assignment_warning(film, :unready_film) ] }
        end
        result = QualityManagement::AssignInitialFilmQualities.call(film_id: film.id)
        warnings = result.fetch(:film_quality_set).nil? ? [ assignment_warning(film, :no_qualities) ] : []
        result.merge(warnings:)
      end

      private

      def assignment_warning(film, reason)
        warning = { tmdb_id: @tmdb_id, film_id: film.id, reason:,
          message: I18n.t("registry.assignment.warnings.#{reason}", film_id: film.id) }
        Rails.logger.warn(warning.to_json)
        warning
      end
    end
  end
end
