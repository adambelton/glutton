module Library
  class RatingIconButton < Shared::Base
    def initialize(film:, url: nil, readonly: false, value: nil, notes: false, return_to: nil)
      @film, @url, @readonly, @value, @notes = film, url, readonly, value, notes
      @return_to = return_to
    end

    def view_template
      title = @film.title
      label = t(@value.present? ? "library.browser.edit_film_rating" : "library.browser.rate_film", title:)
      tooltip = if @value.present?
        t("library.browser.edit_rating", value: rating_vocabulary.label(@value))
      else
        t("library.browser.rate", value: rating_vocabulary.label(::Ratings::RatingFilm::NOT_RATED))
      end
      description = t(@notes ? "library.browser.notes_present" : "library.browser.notes_absent")
      params = { film_id: @film.id, return_to: @return_to }.compact
      render CardAction.new(url: @url, method: :get, params:, label:, tooltip:, film_title: title, readonly: @readonly,
        class: "ui-action-button library-rating-icon", aria: { label:, description:, disabled: ("true" if @url.blank? && !@readonly) }) do
        render ::Ratings::RatingIndicator.new(value: @value, notes: @notes)
      end
    end
  end
end
