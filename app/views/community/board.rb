module Views
  module Community
    class Board < ::Views::Base
      RESULTS_FRAME = "community-board-results"

      def initialize(posts_page:, can_post:, query:, can_access_moderation:)
        @posts_page = posts_page
        @can_post = can_post
        @query = query
        @can_access_moderation = can_access_moderation
      end

      def view_template
        page(title: t("community.title"), class: "community-board-page", heading_outside_card: true, heading_action: search_form) do
          suspended = ::Community::Membership::Access.suspended?(user: current_user)
          board_actions if @can_post || @can_access_moderation
          tag(:turbo_frame, id: RESULTS_FRAME, target: "_top", aria: { live: "polite" }) do
            post_list
            text_link(t("community.curations.complete_setup"), account_community_path) unless @can_post || suspended
            pagination
            moderation_link("community-board-moderation-mobile") if @can_access_moderation
          end
        end
      end

      private

      def board_actions
        div(class: "community-board-actions flex flex-wrap items-center gap-2 pb-2") do
          moderation_link("community-moderation-link") if @can_access_moderation
          create_curation_action if @can_post
        end
      end

      def moderation_link(class_name)
        render RubyUI::Link.new(href: community_moderation_reports_path, class: "ui-link #{class_name}") do
          t("community.moderation.title")
        end
      end

      def search_form
        Shared::CollectionSearchForm.new(path: community_path, clear_path: community_path, label: t("community.search.label"),
          query: @query, input_id: "community-board-query", frame: RESULTS_FRAME, css_class: "community-board-search")
      end

      def post_list
        if @posts_page.entries.any?
          ul(class: "community-post-grid") do
            @posts_page.entries.each do |entry|
              li { render card_for(entry) }
            end
          end
        else
          p(class: "ui-empty") { t(@query.present? ? "community.search.no_matches" : "community.board_empty") }
        end
      end

      def card_for(entry)
        case entry
        when ::Community::Board::BrowseCurations::BoardEntry
          ::Community::CurationCard.new(entry:)
        when ::Community::Board::BrowseCommunityBoard::DebriefEntry
          ::Community::FilmDebriefCard.new(entry:, can_post: @can_post)
        end
      end

      def create_curation_action
        render RubyUI::Link.new(href: new_community_post_path, variant: :primary, size: :xl, class: "ui-action-button ms-auto h-auto max-w-full") do
          t("community.curations.create")
        end
      end

      def pagination
        number = @posts_page.number
        total = @posts_page.total_pages
        nav(class: "community-board-pagination", aria: { label: t("community.pagination.label") }) do
          if number > 1
            text_link(t("community.pagination.previous"), community_path(q: @query.presence, page: (number - 1 if number > 2)),
              rel: "prev", data: { turbo_frame: RESULTS_FRAME })
          end
          span { t("community.pagination.page", number:) }
          if number < total
            text_link(t("community.pagination.next"), community_path(q: @query.presence, page: number + 1),
              rel: "next", data: { turbo_frame: RESULTS_FRAME })
          end
        end
      end
    end
  end
end
