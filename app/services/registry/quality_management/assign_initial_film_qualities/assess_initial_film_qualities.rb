module Registry
  module QualityManagement
    class AssignInitialFilmQualities
      class AssessInitialFilmQualities
        VERSION = "1".freeze
        MINIMUM_SUPPORT = 0.60

        def initialize(judgment:, source:, definitions:, categories:)
          @judgment = judgment
          @source = source
          @definitions = definitions
          @categories = categories
        end

        def call
          unless @judgment.covers?(source: @source, definitions: @definitions)
            raise Errors::AssignmentFailed.new(reason: :stale_inputs)
          end

          existing = compatible_assessment
          return existing if existing.present?

          output = { "tmdb_metadata" => @source.fetch("tmdb_metadata"), "categories" => @categories,
            "minimum_support" => MINIMUM_SUPPORT, "selection_decisions" => selection_decisions }
          metadata = FilmQualityJudgment.wikipedia_metadata(@source)
          output["wikipedia_metadata"] = metadata unless metadata == @judgment.provenance.fetch("wikipedia")
          Film.transaction do
            film = Film.lock.find(@judgment.film_id)
            Film.uncached { compatible_assessment } || FilmQualityAssessment.create!(film:, film_quality_judgment: @judgment,
              selection_policy_version: VERSION, output:)
          end
        end

        private

        def compatible_assessment
          @judgment.film_quality_assessments.where(selection_policy_version: VERSION).order(:id).detect do |candidate|
            candidate.output.fetch("minimum_support") == MINIMUM_SUPPORT &&
              candidate.matches_source?(@source) && candidate.matches_vocabulary?(@definitions, @categories)
          end
        end

        def selection_decisions
          reasons = FilmQualityAssessment::SelectionReasons
          probabilities = @judgment.probabilities
          @categories.flat_map do |category|
            ranked = @definitions.select { |definition| definition.fetch("quality_category_id") == category.fetch("id") }
              .sort_by { |definition| [ -probabilities.fetch(definition.fetch("id").to_s), definition.fetch("id") ] }
            ranked.each_with_index.map do |definition, index|
              quality_id = definition.fetch("id")
              supported = probabilities.fetch(quality_id.to_s) >= MINIMUM_SUPPORT
              selected = supported && index < category.fetch("maximum_qualities")
              { "quality_id" => quality_id, "quality_category_id" => category.fetch("id"),
                "rank" => index + 1,
                "reason" => supported ? (selected ? reasons::SELECTED : reasons::CATEGORY_CEILING) : reasons::BELOW_THRESHOLD }
            end
          end
        end
      end
    end
  end
end
