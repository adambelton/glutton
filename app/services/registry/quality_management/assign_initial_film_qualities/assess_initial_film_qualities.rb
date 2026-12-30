module Registry
  module QualityManagement
    class AssignInitialFilmQualities
      class AssessInitialFilmQualities
        VERSION = "1".freeze
        MINIMUM_SUPPORT = 0.60

        def initialize(judgment:, source:, definitions:, categories:)
          @judgment = judgment
          @inputs = { "source" => source, "definitions" => definitions, "categories" => categories,
            "minimum_support" => MINIMUM_SUPPORT }
        end

        def call
          unless @judgment.covers?(source: @inputs.fetch("source"), definitions: @inputs.fetch("definitions"))
            raise Errors::AssignmentFailed.new(reason: :stale_inputs)
          end

          existing = compatible_assessment
          return existing if existing.present?

          decisions = selection_decisions
          output = @inputs.merge("status" => "completed", "assessed_at" => Time.current.utc.iso8601,
            "selection_decisions" => decisions, "evidence" => {},
            "selected_quality_ids" => decisions.filter_map { |decision| decision.fetch("quality_id") if decision.fetch("selected") })
          Film.transaction do
            film = Film.lock.find(@judgment.film_id)
            Film.uncached { compatible_assessment } || FilmQualityAssessment.create!(film:, film_quality_judgment: @judgment,
              selection_policy_version: VERSION, output:)
          end
        end

        private

        def compatible_assessment
          @judgment.film_quality_assessments.where(selection_policy_version: VERSION).order(:id).detect do |candidate|
            candidate.output.slice(*@inputs.keys) == @inputs
          end
        end

        def selection_decisions
          support = @judgment.support
          @inputs.fetch("categories").flat_map do |category|
            ranked = @inputs.fetch("definitions").select { |definition| definition.fetch("quality_category_id") == category.fetch("id") }
              .sort_by { |definition| [ -support.fetch(definition.fetch("id").to_s), definition.fetch("id") ] }
            ranked.each_with_index.map do |definition, index|
              quality_id = definition.fetch("id")
              supported = support.fetch(quality_id.to_s) >= MINIMUM_SUPPORT
              selected = supported && index < category.fetch("maximum_qualities")
              { "quality_id" => quality_id, "quality_category_id" => category.fetch("id"),
                "support" => support.fetch(quality_id.to_s), "rank" => index + 1,
                "maximum_qualities" => category.fetch("maximum_qualities"), "selected" => selected,
                "reason" => supported ? (selected ? "selected" : "category_ceiling") : "below_threshold" }
            end
          end
        end
      end
    end
  end
end
