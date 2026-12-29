module Registry
  module QualityManagement
    class AssignInitialFilmQualities
      extend Monitoring::Instrumentation
      instrument_operations :call, expected_failure: ->(error) do
        if error.is_a?(Errors::AssignmentFailed)
          { stale_inputs: ActivityMonitoring::BusinessOutcomes::SUPERSEDED,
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
        definitions, categories = self.class.capture_vocabulary
        acceptance_version = AcceptInitialFilmQualities::VERSION

        judgment = ObtainFilmQualityJudgment.new(film:, source:, definitions:).call(context: @context)
        assessment = AssessInitialFilmQualities.new(judgment:, source:, definitions:, categories:).call
        ActivityMonitoring.record_metadata(film_quality_assessment_id: assessment.id)
        set = AcceptInitialFilmQualities.call(film:, assessment:, expected_head:,
          acceptance_version:)
        { film: set&.film || film, film_quality_set: set, film_qualities: set&.film_qualities.to_a,
          film_quality_assessment: assessment }
      rescue ActiveRecord::RecordNotFound
        raise Errors::AssignmentFailed.new(reason: :film_missing), cause: nil
      end

      def self.capture_vocabulary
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
