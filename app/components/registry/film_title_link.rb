module Registry
  class FilmTitleLink < Shared::Base
    def initialize(film:)
      @film = film
    end

    def view_template
      title_key = @film.tmdb_id.present? ? "ui.open_film_on_tmdb" : "ui.find_film_on_tmdb"
      a(href: tmdb_url, class: "film-poster-title-link",
        target: "_blank", rel: "noopener noreferrer", title: t(title_key)) { render FilmTitle.new(film: @film) }
    end

    private

    def tmdb_url
      if @film.tmdb_id.present?
        "https://www.themoviedb.org/movie/#{@film.tmdb_id}"
      else
        "https://www.themoviedb.org/search?#{URI.encode_www_form(query: @film.title)}"
      end
    end
  end
end
