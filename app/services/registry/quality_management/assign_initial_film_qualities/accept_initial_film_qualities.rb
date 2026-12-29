module Registry
  module QualityManagement
    class AssignInitialFilmQualities
      class AcceptInitialFilmQualities
        VERSION = "1".freeze

        def self.call(film:, assessment:, expected_head:, acceptance_version:)
          Film.transaction do
            owner = Film.lock.find(film.id)
            # Stabilise both existing rows and vocabulary membership until the pointer commits.
            Film.connection.execute("LOCK TABLE quality_categories, qualities IN SHARE MODE")
            candidate = owner.film_quality_assessments.find_by(id: assessment.id)
            unless candidate&.film_quality_judgment_id.present?
              raise Errors::AssignmentFailed.new(reason: :invalid_response)
            end
            unless current_policies?(candidate, acceptance_version) && candidate.output.fetch("source") == owner.quality_source &&
                candidate.output.values_at("definitions", "categories") == AssignInitialFilmQualities.capture_vocabulary
              raise Errors::AssignmentFailed.new(reason: :stale_inputs)
            end

            current = owner.current_film_quality_set
            if current.present? && current.film_quality_assessment_id == candidate.id && current.acceptance_policy_version == VERSION
              current.verify_membership!
              current
            else
              owner.apply_initial_qualities!(assessment: candidate, expected_head:, acceptance_version:)
            end
          end
        end

        def self.current_policies?(assessment, acceptance_version)
          judgment = assessment.film_quality_judgment
          acceptance_version == VERSION &&
            assessment.selection_policy_version == AssessInitialFilmQualities::VERSION &&
            assessment.output.fetch("minimum_support") == AssessInitialFilmQualities::MINIMUM_SUPPORT &&
            judgment.inference_policy_version == FilmQualityJudge::VERSION &&
            judgment.model == FilmQualityJudge.model.fetch(:model)
        end
        private_class_method :current_policies?
      end
    end
  end
end
