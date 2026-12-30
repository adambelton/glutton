module Registry
  class FilmQuality < ApplicationRecord
    belongs_to :film_quality_set
    belongs_to :quality
    has_one :film, through: :film_quality_set
    has_one :film_quality_assessment, through: :film_quality_set

    scope :current, -> { where(film_quality_set_id: Film.select(:current_film_quality_set_id)) }

    validate :selected_membership, on: :create

    def readonly?
      super || persisted?
    end

    private

    # Only the migration writes observed members. A complete generated set
    # already contains every permitted quality under the unique set/quality key.
    def selected_membership
      unless film_quality_set&.film_quality_assessment&.selected_quality_ids&.include?(quality_id)
        errors.add(:film_quality_set, :invalid)
      end
    end
  end
end
