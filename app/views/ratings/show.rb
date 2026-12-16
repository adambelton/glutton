module Views
  module Ratings
    class Show < ::Views::Base
      MAIN_FRAME_ID = "rating-page-main"

      def initialize(sidebar:, form: nil, back_to: nil, back_label: nil, error: nil, reopen_path: nil)
        @sidebar, @form = sidebar, form
        @back_to, @back_label = back_to, back_label
        @error, @reopen_path = error, reopen_path
      end

      def view_template
        render Shared::SidebarPageLayout.new(title: t("ratings.browser.title"), sidebar: @sidebar,
          sidebar_label: t("ratings.activity.recent_activity"), sidebar_drawer: true) do
          tag(:"turbo-frame", id: MAIN_FRAME_ID, target: "_top", class: "block") do
            div(class: "ui-card") { rating_content }
            div(class: "ui-secondary-links") { text_link(@back_label, @back_to) } if @back_to.present?
          end
          render Shared::FilmActionConfirmationDialog.new
        end
      end

      private

      def rating_content
        if @reopen_path.present?
          p(role: "alert") { @error }
          p { text_link(t("ratings.browser.reload"), @reopen_path) }
        elsif @form.present?
          render @form
        else
          p(class: "ui-empty") { t("ratings.browser.empty") }
        end
      end
    end
  end
end
