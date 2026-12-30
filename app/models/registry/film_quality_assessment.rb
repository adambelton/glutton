module Registry
  class FilmQualityAssessment < ApplicationRecord
    belongs_to :film
    belongs_to :film_quality_judgment
    has_many :film_quality_sets, dependent: :restrict_with_exception
    has_many :film_qualities, through: :film_quality_sets

    validates :selection_policy_version, presence: true
    validate :complete_selection

    def readonly?
      super || persisted?
    end

    def selected_quality_ids
      output.fetch("selection_decisions").filter_map do |decision|
        decision.fetch("quality_id") if decision.fetch("reason") == "selected"
      end
    end

    def selected_quality_ids_for(film:)
      raise Errors::AssignmentFailed.new(reason: :invalid_response) unless film_id == film.id
      raise Errors::AssignmentFailed.new(reason: :stale_inputs) unless matches_source?(film.quality_source)

      selected_quality_ids
    end

    def matches_source?(source)
      film_quality_judgment.covers_source?(source) &&
        output.fetch("tmdb_metadata") == source.fetch("tmdb_metadata") &&
        wikipedia_metadata == FilmQualityJudgment.wikipedia_metadata(source)
    end

    def matches_vocabulary?(definitions, categories)
      output.fetch("categories") == categories &&
        film_quality_judgment.input.fetch("definitions") == FilmQualityJudgment.inference_definitions(definitions) &&
        output.fetch("selection_decisions").to_h { |d| d.values_at("quality_id", "quality_category_id") } ==
          definitions.to_h { |d| d.values_at("id", "quality_category_id") }
    end

    def wikipedia_context
      input = film_quality_judgment.input
      wikipedia_metadata.merge(input.fetch("source").fetch("wikipedia_context"),
        "source_paragraphs" => input.fetch("state").fetch("source_paragraphs"))
    end

    private

    def wikipedia_metadata
      output.fetch("wikipedia_metadata") { film_quality_judgment.provenance.fetch("wikipedia") }
    end

    def complete_selection
      return if film_quality_judgment.blank?

      decisions = output["selection_decisions"]
      unless decisions.is_a?(Array) && decisions.all? { |d| d.is_a?(Hash) && %w[quality_id quality_category_id rank reason].all? { |key| d.key?(key) } } &&
          decisions.pluck("quality_id").tally == film_quality_judgment.input.fetch("definitions").pluck("id").tally
        errors.add(:output, :invalid)
      end
    end
  end
end
