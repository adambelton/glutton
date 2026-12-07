module Views
  module Dashboard
    class Show < Base
      def initialize(overview:)
        @overview = overview
      end

      def view_template
        page(title: t("ui.home"), class: "dashboard-page", heading_outside_card: true) do
          div(class: "dashboard-grid", data: { controller: "dashboard-layout" }) do
            div(class: "dashboard-main", data: { dashboard_layout_target: "main" }) do
              render ::Ratings::OverviewCard.new(films: @overview.ratings_preview,
                rated_count: @overview.rated_count, observation_count: @overview.observation_count)
              profile_card if @overview.profile.present?
              render ::Recommendations::OverviewCard.new(ranking: @overview.recommendations, stats: @overview.recommendation_stats)
              render ::Library::OverviewCard.new(collection: @overview.library)
              activity_panel
            end
            div(class: "dashboard-context", tabindex: "0", data: { controller: "viewport-sidebar", dashboard_layout_target: "context" }) { community_panel }
          end
        end
      end

      private

      def profile_card
        render ::Ratings::ProfileOverviewCard.new(profile: @overview.profile, evidence_counts: @overview.preference_evidence,
          rated_count: @overview.rated_count, observation_count: @overview.observation_count)
      end

      def activity_panel
        render Shared::OverviewPanel.new(id: "dashboard-activity", title: t("dashboard.activity"), layout_target: "activity") do
          if @overview.activity.present?
            ol(class: "dashboard-timeline", role: "list") do
              @overview.activity.each { |entry| activity_entry(entry) }
            end
          else
            p(class: "dashboard-evidence") { t("dashboard.activity_empty") }
          end
        end
      end

      def activity_entry(entry)
        li do
          render ::Registry::FilmPoster.new(film: entry.film, placeholder: :wordmark)
          div(class: "dashboard-activity-details") do
            h3 { render ::Registry::FilmTitleLink.new(film: entry.film) }
            p { t("dashboard.activities.#{entry.action}") }
            time(datetime: entry.occurred_at.iso8601) { I18n.l(entry.occurred_at.to_date, format: :dashboard) }
          end
        end
      end

      def community_panel
        catalogue = @overview.catalogue
        render Shared::OverviewPanel.new(id: "dashboard-community", title: t("dashboard.community"), class_name: "dashboard-community") do
          if @overview.member_since.present?
            p { t("dashboard.member_since", date: I18n.l(@overview.member_since.to_date, format: :dashboard)) }
          end
          h3 { t("dashboard.catalogue") }
          render Shared::StatTiles.new(class_name: "dashboard-community-totals", items: [
            [ t("dashboard.registered_members"), @overview.member_count ],
            [ t("dashboard.catalogue_films"), catalogue.film_count ]
          ])
          render ::Registry::FilmPreview.new(title: t("dashboard.catalogue_additions"), items: catalogue.recent_additions,
            empty_message: t("dashboard.catalogue_additions_empty"))
        end
      end
    end
  end
end
