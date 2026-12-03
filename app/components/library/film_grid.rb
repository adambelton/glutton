module Library
  class FilmGrid < Shared::Base
    def initialize(entries:, link_titles:)
      @entries, @link_titles = entries, link_titles
    end

    def view_template(&block)
      render Shared::FilmPosterGrid.new(items: @entries, class_name: "library-films") do |library_film, index|
        render ::Registry::FilmPosterTile.new(film: library_film.film, class_name: "library-film", link_title: @link_titles) do
          if block.present?
            yield library_film, index
          else
            render ::Library::LibraryFilmCardControls.new(library_film:)
          end
        end
      end
    end
  end
end
