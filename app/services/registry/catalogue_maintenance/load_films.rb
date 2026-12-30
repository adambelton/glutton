module Registry
  module CatalogueMaintenance
    class LoadFilms
      extend Monitoring::Instrumentation
      instrument_operations :call

      def self.call(tmdb_ids:, maximum_films:,
        film_loader: LoadFilm)
        new(tmdb_ids:, maximum_films:, film_loader:).call
      end

      def initialize(tmdb_ids:, maximum_films:, film_loader:)
        @tmdb_ids, @maximum_films = tmdb_ids, maximum_films
        @film_loader = film_loader
      end

      def call
        limits = validate_limits!
        raise Errors::InvalidFilmLoad.new(reason: :open_transaction) if Film.connection.transaction_open?

        loaded_film_ids, warnings = [], []
        @tmdb_ids.each do |tmdb_id|
          begin
            result = @film_loader.call(tmdb_id:)
            warnings.concat(result.fetch(:warnings))
            loaded_film_ids << result.fetch(:film).id if result.fetch(:film_qualities).any?
          rescue Registry::Errors::ImportIncomplete => error
            warnings << report_failure(tmdb_id:, reason: :import_failed, detail: error.message,
              failure_reason: error.reason, stage: error.stage)
          rescue Errors::AssignmentFailed => error
            if error.reason == :unexpected_failure
              warnings << report_failure(tmdb_id:, reason: :unexpected_failure)
            else
              warnings << report_failure(tmdb_id:, reason: :assessment_failed, detail: error.message, failure_reason: error.reason)
            end
          rescue StandardError
            warnings << report_failure(tmdb_id:, reason: :unexpected_failure)
          end
        end
        { loaded_film_ids:, warnings:, limits: }
      end

      private

      def validate_limits!
        # The entire external list and its budget are checked before loading the first film.
        raise Errors::InvalidFilmLoad.new(reason: :invalid_tmdb_ids) unless @tmdb_ids.is_a?(Array)
        @tmdb_ids = @tmdb_ids.dup.freeze
        unless @tmdb_ids.any? && @tmdb_ids.all? { |tmdb_id| tmdb_id.is_a?(Integer) && tmdb_id.positive? }
          raise Errors::InvalidFilmLoad.new(reason: :invalid_tmdb_ids)
        end
        unless @maximum_films.is_a?(Integer) && @maximum_films.positive? && @tmdb_ids.size <= @maximum_films
          raise Errors::InvalidFilmLoad.new(reason: :invalid_film_limit)
        end
        { films: @tmdb_ids.size, maximum_requests: @tmdb_ids.size }
      end

      def report_failure(tmdb_id:, reason:, detail: nil, **context)
        warning = { tmdb_id:, film_id: Film.find_by(tmdb_id:)&.id, reason:,
          message: I18n.t("registry.loading.warnings.#{reason}", tmdb_id:, detail:) }.merge(context)
        Rails.logger.warn(warning.to_json)
        warning
      end
    end
  end
end
