module Shared
  class FilmActionForm < Shared::Base
    def initialize(url:, action_label:, film_title:, method: :post, params: {}, data: {}, readonly: false)
      @url, @method, @params, @readonly = url, method, params, readonly
      @data = data.merge(film_confirmation_title: action_label, film_confirmation_film: film_title)
    end

    def view_template(&block)
      render ActionForm.new(url: @url, method: @method, params: @params, data: @data, readonly: @readonly), &block
    end
  end
end
