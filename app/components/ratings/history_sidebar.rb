module Ratings
  class HistorySidebar < Shared::Base
    DETAILS_ID = "rating-history-filter-details".freeze

    def initialize(history:)
      @history = history
    end

    def view_template
      filter = t("ratings.activity.history_filters.#{@history.filter}")
      render Shared::SidebarDrawerToggle.new(label: t("ratings.activity.history_filter_trigger", filter:),
        text: filter, controls: DETAILS_ID)
      div(id: DETAILS_ID, class: "sidebar-drawer-content rating-history-filter-details") do
        h2 { t("ratings.activity.history_filter") }
        nav(class: "rating-history-filters", aria: { label: t("ratings.activity.history_filter") }) do
          RatingRecording::BrowseHistory::FILTERS.each do |option|
            path = history_rating_path(filter: (option unless option == "all"))
            text_link(t("ratings.activity.history_filters.#{option}"), path,
              aria: { current: ("page" if option == @history.filter) })
          end
        end
        section(class: "rating-history-summary", aria: { labelledby: "rating-history-summary-title" }) do
          h2(id: "rating-history-summary-title") { t("ratings.activity.history_summary") }
          ul do
            li { t("ratings.activity.history_rated_count", count: @history.rated_count) }
            li { t("ratings.activity.history_dismissed_count", count: @history.dismissed_count) }
          end
        end
      end
    end
  end
end
