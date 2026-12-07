module Views
  module Ratings
    class Edit < ::Views::Base
      def initialize(rating_film:, previous_rating_id:, value:, notes:, saved_rating:, back_to:, back_label:, errors: nil,
        sidebar: nil, flow_started_at: nil, return_to: nil)
        @rating_film, @previous_rating_id, @value = rating_film, previous_rating_id, value
        @notes, @errors, @saved_rating = notes, errors, saved_rating
        @back_to, @back_label = back_to, back_label
        @sidebar, @flow_started_at = sidebar, flow_started_at
        @return_to = return_to
      end

      def view_template
        if @sidebar.present?
          render ::Ratings::Page.new(sidebar: @sidebar, back_to: @back_to, back_label: @back_label) { rating_form }
        else
          page(title: t("ratings.browser.title"), heading_outside_card: true, back_to: @back_to, back_label: @back_label) { rating_form }
        end
      end

      private

      def rating_form
        render ::Ratings::Form.new(film: @rating_film.film, rating_film_id: @rating_film.id, method: :patch, previous_rating_id: @previous_rating_id,
          value: @value, notes: @notes, errors: @errors, saved_rating: @saved_rating,
          flow_started_at: @flow_started_at, return_to: @return_to)
      end
    end
  end
end
