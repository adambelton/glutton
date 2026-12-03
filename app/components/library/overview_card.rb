module Library
  class OverviewCard < Shared::Base
    def initialize(collection:)
      @collection = collection
    end

    def view_template
      library = @collection
      render Shared::OverviewPanel.new(id: "dashboard-library", title: t("library.browser.title"), path: library_path,
        link_description: t("dashboard.open_library"), class_name: "dashboard-library", layout_target: "library") do
        render Shared::StatTiles.new(items: [
          [ t("library.browser.views.watchlist"), library.watchlist_count, library_path(view: :watchlist) ],
          [ t("library.browser.views.watched"), library.watched_count, library_path(view: :watched) ]
        ])
        render ::Ratings::RatingDistribution.new(title: t("dashboard.watched_ratings"), counts: library.watched_ratings,
          empty_message: t("dashboard.watched_ratings_empty"), filter_path: ->(value) { library_path(view: :watched, ratings: [ value ]) })
        render ::Registry::FilmPreview.new(title: t("dashboard.watchlist_preview"), items: library.watchlist,
          empty_message: t("dashboard.watchlist_preview_empty"))
      end
    end
  end
end
