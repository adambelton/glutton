module Registry
  class Film < ApplicationRecord
    has_many :film_qualities, dependent: :restrict_with_exception
    has_many :film_quality_assessments, dependent: :restrict_with_exception
    has_many :qualities, through: :film_qualities

    scope :without_qualities, -> { where.missing(:film_qualities) }
    scope :excluding_ids, ->(ids) { where.not(id: ids) }
    scope :matching_title, ->(query) { where("films.title ILIKE ?", "%#{sanitize_sql_like(query)}%") }

    def tmdb_details
      Sources::TmdbMetadata.new(tmdb_metadata)
    end

    def has_source_context?
      tmdb_metadata? && wikipedia_context?
    end

    def has_film_qualities?
      film_qualities.exists?
    end

    def apply_initial_qualities!(assessment:)
      with_lock(requires_new: true) do
        raise Errors::AssignmentFailed.new(reason: :unready_film) unless has_source_context?
        raise Errors::AssignmentFailed.new(reason: :already_assigned) if has_film_qualities?
        selected_ids = assessment.selected_quality_ids_for(film: self)
        qualities = Quality.where(id: selected_ids).index_by(&:id)
        selected_ids.each do |quality_id|
          quality = qualities.fetch(quality_id) { raise Errors::AssignmentFailed.new(reason: :stale_inputs) }
          film_qualities.create!(quality:, film_quality_assessment: assessment)
        end
      end
    end

    def import!(tmdb_data:, wikipedia_context:)
      ensure_new_import!
      unless Registry::Sources::WikipediaContext.usable?(wikipedia_context, tmdb_id:)
        raise Registry::Errors::ImportIncomplete.new(stage: :wikipedia, reason: :invalid_response)
      end
      self.wikipedia_context = wikipedia_context
      self.wikidata_id = wikipedia_context.fetch("wikidata_id")
      save_imported_tmdb_data!(tmdb_data)
    end

    def import_with_available_sources!(tmdb_data:, wikidata_id:, wikipedia_context:)
      ensure_new_import!
      unless wikipedia_context.empty? || (Sources::WikipediaContext.valid?(wikipedia_context, tmdb_id:) &&
          wikipedia_context["wikidata_id"] == wikidata_id)
        raise Registry::Errors::ImportIncomplete.new(stage: :wikipedia, reason: :invalid_response)
      end
      self.wikipedia_context = wikipedia_context
      self.wikidata_id = wikidata_id
      save_imported_tmdb_data!(tmdb_data)
    end

    def refresh_tmdb!(tmdb_data:)
      self.title = tmdb_data.fetch(:title)
      self.release_date = tmdb_data.fetch(:release_date)
      self.tmdb_metadata = tmdb_data.fetch(:tmdb_metadata)
      raise Registry::Errors::InvalidTmdbResponse, "TMDB metadata is incomplete" unless tmdb_metadata?

      save!
      self
    end

    validates :title, presence: true
    validates :tmdb_id, numericality: { only_integer: true, greater_than: 0 }, uniqueness: true, allow_nil: true
    validates :wikidata_id, format: { with: /\AQ[1-9][0-9]*\z/ }, allow_nil: true
    validate :source_objects

    private

    def ensure_new_import!
      raise Registry::Errors::ImportIncomplete.new(stage: :persistence, reason: :existing_film) if persisted?
    end

    def save_imported_tmdb_data!(tmdb_data)
      self.title = tmdb_data.fetch(:title)
      self.release_date = tmdb_data.fetch(:release_date)
      self.tmdb_metadata = tmdb_data.fetch(:tmdb_metadata)
      unless tmdb_metadata?
        raise Registry::Errors::ImportIncomplete.new(stage: :tmdb, reason: :invalid_response)
      end
      save!
      self
    end

    def wikipedia_context?
      Registry::Sources::WikipediaContext.usable?(wikipedia_context, tmdb_id:) && wikipedia_context["wikidata_id"] == wikidata_id
    end

    def tmdb_metadata?
      tmdb_metadata.is_a?(Hash) && tmdb_metadata["details"].is_a?(Hash)
    end

    def source_objects
      errors.add(:tmdb_metadata, :invalid) unless tmdb_metadata.is_a?(Hash)
      errors.add(:wikipedia_context, :invalid) unless wikipedia_context.is_a?(Hash)
    end
  end
end
