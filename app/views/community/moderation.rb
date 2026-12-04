module Views
  module Community
    class Moderation < ::Views::Base
      def initialize(queue_page:, state:)
        @queue_page, @state = queue_page, state
      end

      def view_template
        page(title: t("community.moderation.title"), heading_outside_card: true,
          back_to: community_path, back_label: t("community.moderation.back")) do
          render Shared::NavigationTabs.new(label: t("community.moderation.queues"), css_class: "mb-4 border-b") do
            ::Community::Reporting::BrowseReports::STATES.each_key do |state|
              queue_tab(state, t("community.reports.queues.#{state}"))
            end
            queue_tab("active", t("community.suspensions.active"))
            queue_tab("lifted", t("community.suspensions.lifted_tab"))
          end
          if %w[active lifted].include?(@state)
            render ::Community::SuspensionQueue.new(suspensions: @queue_page.entries, state: @state)
          elsif @queue_page.entries.empty?
            p(class: "ui-empty") { t("community.reports.empty.#{@state}") }
          else
            render ::Community::ReportTable.new(reports: @queue_page.entries, resolved: @state == "resolved")
          end
          pagination
        end
      end

      private

      def queue_tab(state, label)
        a(href: queue_path(state), aria: { current: ("page" if @state == state) }) do
          plain label
        end
      end

      def pagination
        number = @queue_page.number
        total = @queue_page.total_pages
        previous = { href: queue_path(@state, page: number - 1), rel: "prev" } if number > 1
        next_page = { href: queue_path(@state, page: number + 1), rel: "next" } if number < total
        render Shared::Pagination.new(page: number, total:, label: t("community.moderation.pagination"), class_name: "community-board-pagination",
          previous:, next_page:)
      end

      def queue_path(state, **params)
        case state
        when "active" then community_suspensions_path(**params)
        when "lifted" then community_suspensions_path(state:, **params)
        else community_moderation_reports_path(state: (state unless state == "open"), **params)
        end
      end
    end
  end
end
