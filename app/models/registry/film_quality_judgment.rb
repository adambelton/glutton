module Registry
  class FilmQualityJudgment < ApplicationRecord
    belongs_to :film
    has_many :film_quality_assessments, dependent: :restrict_with_exception

    validates :model, :inference_policy_version, presence: true
    validate :complete_probabilities

    def self.inference_definitions(definitions)
      definitions.map { |definition| definition.slice("id", "name", "match_rule", "not_sufficient") }
    end

    def self.source_identity(source)
      source.slice("tmdb_id", "wikidata_id").merge(
        "wikipedia_context" => source.fetch("wikipedia_context").slice("language", "page_id", "revision_id"))
    end

    def readonly?
      super || persisted?
    end

    def self.wikipedia_metadata(source)
      source.fetch("wikipedia_context").except("source_paragraphs", "language", "page_id", "revision_id")
    end

    def covers?(source:, definitions:)
      covers_source?(source) && input.fetch("definitions") == self.class.inference_definitions(definitions)
    end

    def covers_source?(source)
      input["source"] == self.class.source_identity(source) &&
        input.dig("state", "film_title") == source["title"] &&
        input.dig("state", "source_paragraphs") == source.dig("wikipedia_context", "source_paragraphs")
    end

    private

    def complete_probabilities
      unless input.is_a?(Hash) && input["definitions"].is_a?(Array) && input["questions"].is_a?(Hash) &&
          input["state"].is_a?(Hash) && input["source"].is_a?(Hash) &&
          input["definitions"].all? { |definition| definition.is_a?(Hash) && definition["id"].is_a?(Integer) } &&
          probabilities.is_a?(Hash) && provenance.is_a?(Hash) && provenance["wikipedia"].is_a?(Hash)
        errors.add(:input, :invalid)
        return
      end
      ids = input.fetch("definitions").map { |definition| definition.fetch("id").to_s }
      unless ids.present? && ids.sort == probabilities.keys.sort &&
          ids.map { |id| "quality_#{id}" }.sort == input.fetch("questions").keys.sort &&
          probabilities.values.all? { |value| value.is_a?(Numeric) && value.finite? && value.between?(0, 1) }
        errors.add(:probabilities, :invalid)
      end
    end
  end
end
