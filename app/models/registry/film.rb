module Registry
  class Film < ApplicationRecord
    has_many :film_qualities, -> { current }, dependent: :restrict_with_exception
    belongs_to :current_film_quality_set, class_name: "FilmQualitySet", optional: true
    has_many :film_quality_sets, dependent: :restrict_with_exception
    has_many :film_quality_judgments, dependent: :restrict_with_exception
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

    def quality_source
      attributes.slice("title", "tmdb_id", "tmdb_metadata", "wikidata_id", "wikipedia_context").deep_dup
    end

    def ensure_initial_qualities_eligible!
      raise Errors::AssignmentFailed.new(reason: :unready_film) unless has_source_context?
      raise Errors::AssignmentFailed.new(reason: :already_assigned) if current_film_quality_set_id.present?
    end

    def apply_initial_qualities!(assessment:, expected_head:, acceptance_version:)
      ensure_initial_qualities_eligible!
      raise Errors::AssignmentFailed.new(reason: :stale_inputs) if expected_head.present?

      accept_quality_set!(assessment:, expected_head:, acceptance_version:, allow_empty: false)
    end

    # Storage invariant for a complete revision, including an intentionally empty one.
    def accept_quality_set!(assessment:, expected_head:, acceptance_version:, allow_empty: true)
      with_lock(requires_new: true) do
        raise Errors::AssignmentFailed.new(reason: :stale_inputs) unless current_film_quality_set_id == expected_head

        assessment = film_quality_assessments.find_by(id: assessment.id)
        unless assessment&.film_quality_judgment_id.present? && assessment.valid?
          raise Errors::AssignmentFailed.new(reason: :invalid_response)
        end
        selected_ids = assessment.selected_quality_ids_for(film: self)
        next if selected_ids.empty? && !allow_empty

        qualities = Quality.where(id: selected_ids).index_by(&:id)
        set = film_quality_sets.create!(film_quality_assessment: assessment, accepted_at: Time.current,
          acceptance_policy_version: acceptance_version)
        selected_ids.each do |quality_id|
          quality = qualities.fetch(quality_id) { raise Errors::AssignmentFailed.new(reason: :stale_inputs) }
          set.film_qualities.create!(film: self, quality:, film_quality_assessment: assessment)
        end
        set.verify_membership!
        update!(current_film_quality_set: set)
        set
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
