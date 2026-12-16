module Registry
  class FilmPreview < Shared::Base
    def initialize(title:, items:, empty_message:, class_name: nil)
      @title, @items, @empty_message, @class_name = title, items, empty_message, class_name
    end

    def view_template(&tile)
      h3 { @title }
      if @items.present?
        render Shared::FilmPosterGrid.new(items: @items, class_name: [ "dashboard-film-grid", @class_name ]) do |item|
          if tile
            tile.call(item)
          else
            render FilmPosterTile.new(film: item, title_tag: :h4, placeholder: :wordmark)
          end
        end
      else
        p(class: "dashboard-evidence") { @empty_message }
      end
    end
  end
end
