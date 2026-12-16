module Shared
  class FilmPosterGrid < Base
    def initialize(items:, class_name: nil)
      @items = items
      @class_name = class_name
    end

    def view_template
      ul(class: [ "film-poster-grid", @class_name ], role: "list") do
        @items.each_with_index { |item, index| yield item, index }
      end
    end
  end
end
