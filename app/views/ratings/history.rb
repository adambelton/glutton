module Views
  module Ratings
    class History < ::Views::Base
      def initialize(history:)
        @history = history
      end

      def view_template
        render Shared::SidebarPageLayout.new(title: t("ratings.activity.history_title"), back_to: new_rating_path,
          back_label: t("ratings.activity.rate_films"),
          sidebar: ::Ratings::HistorySidebar.new(history: @history), sidebar_label: t("ratings.activity.history_filter"), sidebar_drawer: true) do
          div(class: "ui-card rating-history-content") do
            if @history.entries.any?
              ol(class: "rating-history-list", role: "list", aria: { label: t("ratings.activity.history") }) do
                @history.entries.each { |entry| render ::Ratings::HistoryEntry.new(entry:) }
              end
            else
              p(class: "ui-empty") { t("ratings.activity.history_empty.#{@history.filter}") }
            end
            pagination
          end
          render Shared::FilmActionConfirmationDialog.new
        end
      end

      private

      def pagination
        previous = pagination_link(@history.number - 1, "prev") if @history.number > 1
        next_page = pagination_link(@history.number + 1, "next") if @history.number < @history.total_pages
        render Shared::Pagination.new(page: @history.number, total: @history.total_pages,
          label: t("ratings.activity.history_pagination"), class_name: "rating-history-pagination", previous:, next_page:)
      end

      def pagination_link(number, rel)
        filter = @history.filter unless @history.filter == "all"
        { href: history_rating_path(page: (number if number > 1), filter:), rel: }
      end
    end
  end
end
