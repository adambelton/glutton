module Views
  module Ratings
    class Stale < ::Views::Base
      def initialize(error:, back_to:, back_label:, reopen_path:, sidebar: nil)
        @error, @back_to, @back_label, @reopen_path = error, back_to, back_label, reopen_path
        @sidebar = sidebar
      end

      def view_template
        if @sidebar.present?
          render ::Ratings::Page.new(sidebar: @sidebar, back_to: @back_to, back_label: @back_label) { recovery }
        else
          page(title: t("ratings.browser.title"), heading_outside_card: true, back_to: @back_to, back_label: @back_label) { recovery }
        end
      end

      private

      def recovery
        p(role: "alert") { @error }
        p { text_link(t("ratings.browser.reload"), @reopen_path) }
      end
    end
  end
end
