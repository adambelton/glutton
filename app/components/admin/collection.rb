module Admin
  class Collection < Shared::Base
    RESULTS_FRAME = "admin-collection-results"

    def initialize(page:, query:, search:, pagination:, actions: nil)
      @page, @query, @search, @pagination, @actions = page, query, search, pagination, actions
    end

    def view_template
      div(class: "admin-collection") do
        if @actions.present?
          div(class: "admin-collection-toolbar") do
            render @search
            render @actions
          end
        else
          render @search
        end
        tag(:turbo_frame, id: RESULTS_FRAME, target: "_top", aria: { live: "polite" }) do
          if @query.present? && @page.entries.empty?
            p(class: "admin-search-empty", role: "status") { t("admin.search.no_matches") }
          else
            yield
          end
          render @pagination
        end
      end
    end
  end
end
