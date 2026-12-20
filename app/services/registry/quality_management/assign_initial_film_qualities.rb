module Registry
  module QualityManagement
    class AssignInitialFilmQualities
      extend Monitoring::Instrumentation
      instrument_operations :call, expected_failure: ->(error) do
        if error.is_a?(Errors::AssignmentFailed)
          { stale_inputs: ActivityMonitoring::AssessmentOutcomes::SUPERSEDED,
            already_assigned: ActivityMonitoring::AssessmentOutcomes::ALREADY_ASSIGNED }[error.reason]
        end
      end

      def self.call(film_id:, workload_settings: AssessInitialFilmQualities::WORKLOAD_SETTINGS)
        new(film_id:, workload_settings:).call
      end

      def initialize(film_id:, workload_settings:)
        @film_id = film_id
        @workload_settings = workload_settings
      end

      def call
        film = Film.find(@film_id)
        ActivityMonitoring.current_operation_span&.set_film_id(film.id)
        raise Errors::AssignmentFailed.new(reason: :unready_film) unless film.has_source_context?
        raise Errors::AssignmentFailed.new(reason: :already_assigned) if film.has_film_qualities?
        source = { "title" => film.title, "tmdb_id" => film.tmdb_id, "tmdb_metadata" => film.tmdb_metadata,
          "wikidata_id" => film.wikidata_id, "wikipedia_context" => film.wikipedia_context }.deep_dup
        definitions, categories = capture_vocabulary
        assessment = AssessInitialFilmQualities.new(source:, definitions:, categories:, trace_id: ActivityMonitoring.current_trace&.trace_id)
        assessment_error = nil
        begin
          assessment.call(workload_settings: @workload_settings)
        rescue StandardError => error
          assessment_error = error
        end
        film_quality_assessment = Film.transaction do
          FilmQualityAssessment.record!(film: Film.lock.find(@film_id), assessment:)
        end
        ActivityMonitoring.current_operation_span&.set_film_quality_assessment_id(film_quality_assessment.id)
        raise assessment_error if assessment_error

        assigned_film = Film.transaction do
          film = Film.lock.find(@film_id)
          # These short table locks also protect against vocabulary membership phantoms.
          Film.connection.execute("LOCK TABLE quality_categories, qualities IN SHARE MODE")
          unless capture_vocabulary == [ definitions, categories ]
            raise Errors::AssignmentFailed.new(reason: :stale_inputs)
          end
          film.apply_initial_qualities!(assessment: film_quality_assessment)
          film
        end
        { film: assigned_film, film_qualities: assigned_film.film_qualities.to_a, film_quality_assessment: }
      rescue ActiveRecord::RecordNotFound
        raise Errors::AssignmentFailed.new(reason: :film_missing), cause: nil
      end

      private

      def capture_vocabulary
        definitions = Quality.order(:id).map do |quality|
          if quality.match_rule.blank? || quality.not_sufficient.blank?
            raise Errors::AssignmentFailed.new(reason: :invalid_vocabulary)
          end
          { "id" => quality.id, "name" => quality.name, "quality_category_id" => quality.quality_category_id,
            "match_rule" => quality.match_rule, "not_sufficient" => quality.not_sufficient }
        end
        categories = QualityCategory.order(:id).map do |quality_category|
          { "id" => quality_category.id, "name" => quality_category.name, "maximum_qualities" => quality_category.maximum_qualities }
        end
        if definitions.empty? || definitions.any? { |definition| categories.none? { |category| category.fetch("id") == definition.fetch("quality_category_id") } }
          raise Errors::AssignmentFailed.new(reason: :invalid_vocabulary)
        end
        [ definitions, categories ]
      end
    end
  end
end
