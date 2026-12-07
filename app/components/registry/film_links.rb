module Registry
  class FilmLinks < Shared::Base
    def initialize(film:)
      @film = film
    end

    def view_template
      page_id = @film.wikipedia_context["page_id"]
      wikipedia_available = page_id.is_a?(Integer) && page_id.positive?
      return unless @film.tmdb_id.present? || wikipedia_available

      div(class: "film-page-sources") do
        p(class: "film-page-label") { t("registry.film_page.sources") }
        div(class: "film-page-source-links") do
          if @film.tmdb_id.present?
            source_link(t("registry.film_presentation.tmdb"), "https://www.themoviedb.org/movie/#{@film.tmdb_id}")
          end
          if wikipedia_available
            source_link(t("registry.film_presentation.wikipedia"), "https://en.wikipedia.org/w/index.php?curid=#{page_id}")
          end
        end
      end
    end

    private

    def source_link(label, url)
      a(href: url, target: "_blank", rel: "noopener noreferrer") { label }
    end
  end
end
