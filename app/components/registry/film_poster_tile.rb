module Registry
  class FilmPosterTile < Shared::Base
    def initialize(film:, class_name: nil, placeholder: :title, tag_name: :li, title_tag: :h3, title_id: nil, link_title: true, caption: nil)
      @film = film
      @class_name = class_name
      @placeholder = placeholder
      @tag_name = tag_name
      @title_tag = title_tag
      @title_id = title_id
      @link_title = link_title
      @caption = caption
    end

    def view_template
      tag(@tag_name, class: [ "film-poster-tile", @class_name ]) do
        render FilmPoster.new(film: @film, placeholder: @placeholder)
        yield if block_given?
        tag(@title_tag, id: @title_id, class: "film-poster-title") { film_title }
        render @caption if @caption.present?
      end
    end

    private

    def film_title
      if @link_title
        render FilmTitleLink.new(film: @film)
      else
        render FilmTitle.new(film: @film)
      end
    end
  end
end
