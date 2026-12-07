module Registry
  class FilmPagesController < ApplicationController
    rescue_from ActiveRecord::RecordNotFound, with: :render_unavailable

    def show
      id = params[:id]
      return render_unavailable unless id.is_a?(String) && id.match?(/\A[1-9]\d{0,18}\z/)

      film_page = CatalogueQueries::ViewFilmPage.call(film_id: id, user_id: current_user.id)
      back_to = back_path(id)
      destination = t(return_destination_titles.fetch(URI.parse(back_to).path))
      back_label = t("registry.film_page.back_to", destination:)
      render ::Views::Registry::FilmPage.new(film_page:, back_to:, back_label:)
    end

    private

    def render_unavailable
      render ::Views::Registry::FilmPage.new, status: :not_found
    end

    def back_path(film_id)
      origin = referrer_destination
      if origin.present?
        session[:film_page_origin] = { "film_id" => film_id, "destination" => origin }
      else
        saved = session[:film_page_origin]
        origin = saved["destination"] if saved.present? && saved["film_id"] == film_id
      end
      Identity::ReturnDestination.resolve(origin) || home_path
    end

    def referrer_destination
      return unless request.referer.present?

      referrer = URI.parse(request.referer)
      return unless referrer.is_a?(URI::HTTP) && referrer.origin == request.base_url
      return unless return_destination_titles.key?(referrer.path)
      return if Rack::Utils.parse_query(referrer.query || "")["return_to"] == "film"

      Identity::ReturnDestination.capture(referrer.request_uri)
    rescue URI::InvalidURIError, ArgumentError
      nil
    end

    def return_destination_titles
      {
        home_path => "ui.home",
        library_path => "library.browser.title",
        new_rating_path => "ratings.browser.title",
        edit_rating_path => "ratings.browser.title",
        history_rating_path => "ratings.activity.history_title",
        recommendation_path => "recommendations.title",
        glutton_profile_path => "account.profile"
      }
    end
  end
end
