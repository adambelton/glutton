module Recommendations
  class OverviewCard < Shared::Base
    def initialize(ranking:, stats:)
      @ranking, @stats = ranking, stats
    end

    def view_template
      ranking = @ranking
      stats = @stats
      render Shared::OverviewPanel.new(id: "dashboard-recommendations", title: t("recommendations.title"),
        path: (recommendation_path if ranking.unlocked?), link_description: t("dashboard.open_recommendations"),
        class_name: "dashboard-recommendations") do
        render Shared::StatTiles.new(class_name: "dashboard-recommendation-totals", items: [
          [ t("dashboard.recommendation_accepted"), stats.accepted ],
          [ t("dashboard.recommendation_rejected"), stats.rejected ]
        ])
        render ::Registry::FilmPreview.new(title: t("dashboard.films_to_consider"), items: ranking.matches,
          class_name: "dashboard-preview-grid dashboard-recommendation-grid", empty_message: recommendation_placeholder(ranking)) do |match|
          caption = ::Recommendations::MatchScore.new(percentage: match.match_percentage, tooltip_id: "dashboard-match-#{match.film.id}")
          render ::Registry::FilmPosterTile.new(film: match.film, title_tag: :h4, placeholder: :wordmark, caption:)
        end
        render ::Ratings::RatingDistribution.new(title: t("dashboard.accepted_recommendation_ratings"),
          counts: stats.rating_counts, as_percentages: true)
      end
    end

    private

    def recommendation_placeholder(ranking)
      return t("dashboard.films_to_consider_empty") if ranking.unlocked?

      t("dashboard.films_to_consider_locked", assessed: ranking.assessed_film_count, required: ranking.minimum_assessed_films)
    end
  end
end
