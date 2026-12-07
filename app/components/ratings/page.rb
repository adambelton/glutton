module Ratings
  class Page < Shared::Base
    MAIN_FRAME_ID = "rating-page-main"

    def initialize(sidebar:, back_to: nil, back_label: nil)
      @sidebar, @back_to, @back_label = sidebar, back_to, back_label
    end

    def view_template
      activity = t("ratings.activity.recent_activity")
      render Shared::SidebarPageLayout.new(title: t("ratings.browser.title"), sidebar: @sidebar, sidebar_label: activity,
        sidebar_drawer: true) do
        tag(:"turbo-frame", id: MAIN_FRAME_ID, target: "_top", class: "block") do
          div(class: "ui-card") { yield }
          div(class: "ui-secondary-links") { text_link(@back_label, @back_to) } if @back_to.present?
        end
        render Shared::FilmActionConfirmationDialog.new
      end
    end
  end
end
