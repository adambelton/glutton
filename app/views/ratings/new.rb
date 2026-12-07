module Views
  module Ratings
    class New < ::Views::Base
      def initialize(rating_film:, requested_film_id:, value: nil, notes: nil, errors: nil, flow_started_at: nil,
        back_to: nil, back_label: nil, sidebar: nil, return_to: nil)
        @rating_film, @requested_film_id, @value = rating_film, requested_film_id, value
        @notes, @errors = notes, errors
        @flow_started_at = flow_started_at
        @back_to, @back_label = back_to, back_label
        @sidebar = sidebar
        @return_to = return_to
      end

      def view_template
        if @sidebar.present?
          render ::Ratings::Page.new(sidebar: @sidebar, back_to: @back_to, back_label: @back_label) { rating_activity }
        else
          page(title: t("ratings.browser.title"), heading_outside_card: true, back_to: @back_to, back_label: @back_label) { rating_activity }
        end
      end

      private

      def rating_activity
        if @rating_film.present?
          reopened = @rating_film.dismissed? && %w[history flow].include?(@return_to)
          render ::Ratings::Form.new(film: @rating_film.film, rating_film_id: @rating_film.id, method: :post, value: @value, notes: @notes, errors: @errors,
            dismissible: @requested_film_id.blank? || reopened, requested_film_id: @requested_film_id, flow_started_at: @flow_started_at,
            return_to: @return_to)
          render Shared::FilmActionConfirmationDialog.new if @sidebar.blank? && (@requested_film_id.blank? || reopened)
        else
          p(class: "ui-empty") { t("ratings.browser.empty") }
        end
      end
    end
  end
end
