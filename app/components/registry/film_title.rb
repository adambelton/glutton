module Registry
  class FilmTitle < Shared::Base
    def initialize(film: nil, title: film.title, release_date: film.release_date)
      @title, @release_date = title, release_date
    end

    def text
      [ @title, year_label ].compact.join(" ")
    end

    def view_template
      plain @title
      if @release_date.present?
        plain " "
        span(class: "film-year") { year_label }
      end
    end

    private

    def year_label
      I18n.t("registry.film_presentation.year", year: @release_date.year) if @release_date.present?
    end
  end
end
