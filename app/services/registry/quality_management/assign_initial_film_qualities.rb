module Registry
  module QualityManagement
    class AssignInitialFilmQualities
      extend Monitoring::Instrumentation
      instrument_operations :call, expected_failure: ->(error) do
        if error.is_a?(Errors::AssignmentFailed)
          { film_missing: ActivityMonitoring::BusinessOutcomes::REMOVED,
            stale_inputs: ActivityMonitoring::BusinessOutcomes::SUPERSEDED,
            already_assigned: ActivityMonitoring::BusinessOutcomes::ALREADY_ASSIGNED }[error.reason]
        end
      end

      def self.call(film_id:, context: nil)
        new(film_id:, context:).call
      end

      def initialize(film_id:, context:)
        @film_id = film_id
        @context = context
      end

      def call
        film = Film.find(@film_id)
        ActivityMonitoring.record_metadata(film_id: film.id)
        film.ensure_initial_qualities_eligible!
        expected_head = film.current_film_quality_set_id
        source = film.quality_source
        definitions, categories = CaptureQualityVocabulary.call
        acceptance_version = AcceptInitialFilmQualities::VERSION

        judgment = ObtainFilmQualityJudgment.new(film:, source:, definitions:).call(context: @context)
        assessment = AssessInitialFilmQualities.new(judgment:, source:, definitions:, categories:).call
        ActivityMonitoring.record_metadata(film_quality_assessment_id: assessment.id)
        set = AcceptInitialFilmQualities.call(film:, assessment:, expected_head:,
          acceptance_version:)
        { film: set&.film || film, film_quality_set: set, film_qualities: set&.film_qualities.to_a,
          film_quality_assessment: assessment }
      rescue ActiveRecord::RecordNotFound => error
        raise unless error.model == Film.name

        raise Errors::AssignmentFailed.new(reason: :film_missing), cause: nil
      end
    end
  end
end
