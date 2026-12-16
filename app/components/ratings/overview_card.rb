module Ratings
  class OverviewCard < Shared::Base
    def initialize(films:, rated_count:, observation_count:)
      @films, @rated_count, @observation_count = films, rated_count, observation_count
    end

    def view_template
      render Shared::OverviewPanel.new(id: "dashboard-ratings", title: t("ratings.browser.title"), path: new_rating_path,
        class_name: "dashboard-ratings") do
        render Shared::StatTiles.new(items: [
          [ t("dashboard.rating_stats.rated"), @rated_count ],
          [ t("dashboard.rating_stats.with_notes"), @observation_count ]
        ])
        render ::Registry::FilmPreview.new(title: t("dashboard.films_to_rate"), items: @films,
          class_name: "dashboard-preview-grid dashboard-ratings-grid", empty_message: t("dashboard.films_to_rate_empty"))
      end
    end
  end
end
