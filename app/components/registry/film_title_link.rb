module Registry
  class FilmTitleLink < Shared::Base
    def initialize(film:)
      @film = film
    end

    def view_template
      a(href: registry_film_path(@film), class: "film-poster-title-link") { render FilmTitle.new(film: @film) }
    end
  end
end
