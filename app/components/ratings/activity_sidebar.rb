module Ratings
  class ActivitySidebar < Shared::Base
    DETAILS_ID = "ratings-activity-details".freeze

    def initialize(recent_history:, flow_started_at: nil, changes: [], pending: false, rated_count: nil)
      @recent_history, @flow_started_at = recent_history, flow_started_at
      @changes = changes.index_by { |change| change.fetch(:rating_id) }
      @pending, @rated_count = pending, rated_count
    end

    def view_template
      div(class: "rating-activity-sidebar") do
        if @rated_count.present?
          div(class: "ui-card rating-activity-progress") do
            p { t("ratings.activity.rated_count", count: @rated_count) }
            render Shared::SidebarDrawerToggle.new(label: t("ratings.activity.recent_activity"), controls: DETAILS_ID)
          end
        end
        div(id: DETAILS_ID, class: "sidebar-drawer-content rating-activity-details") do
          div(class: "ui-card rating-activity-scroll", role: "region", tabindex: "0", aria: { labelledby: "ratings-recent-activity" }) do
            h2(id: "ratings-recent-activity") { t("ratings.activity.recent_activity") }
            yield if block_given?
            if @recent_history.any?
              ol(class: "rating-history-preview", role: "list", aria: { label: t("ratings.activity.history") }) do
                @recent_history.each do |entry|
                  render HistoryEntry.new(entry:, in_sidebar: true, flow_started_at: @flow_started_at, profile_update: @changes[entry.rating_id])
                end
              end
            elsif !@pending
              p { t("ratings.activity.no_profile_updates") }
            end
          end
          div(class: "ui-card rating-activity-footer") do
            text_link(t("ratings.activity.view_all_history"), history_rating_path)
          end
        end
      end
    end
  end
end
