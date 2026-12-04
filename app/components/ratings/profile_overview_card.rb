module Ratings
  class ProfileOverviewCard < Shared::Base
    include Shared::NumberFormatting

    def initialize(profile:, evidence_counts:, rated_count:, observation_count:)
      @profile, @evidence_counts = profile, evidence_counts
      @rated_count, @observation_count = rated_count, observation_count
    end

    def view_template
      profile = @profile
      rankings = profile.fetch(:quality_rankings)
      render Shared::OverviewPanel.new(id: "dashboard-profile", title: t("account.profile"), path: glutton_profile_path,
        link_description: t("dashboard.open_profile")) do
        if profile.fetch(:summary).present?
          p(class: "dashboard-profile-summary") { profile.fetch(:summary) }
        elsif profile.fetch(:insufficient_evidence)
          p(class: "dashboard-evidence dashboard-profile-empty") { t("account.insufficient_profile_evidence") }
        else
          message = @observation_count.zero? ? "dashboard.profile_summary_empty" : "dashboard.profile_summary_pending"
          p(class: "dashboard-evidence dashboard-profile-empty") { t(message) }
        end
        if rankings.values.any?(&:present?)
          div(class: "dashboard-quality-rankings") do
            rankings.each { |direction, qualities| quality_ranking_group(direction, qualities) }
          end
        else
          message = @rated_count.zero? ? "dashboard.qualities.empty" : "dashboard.qualities.unranked"
          p(class: "dashboard-evidence dashboard-profile-empty") { t(message) }
        end
        preference_evidence
      end
    end

    private

    def preference_evidence
      counts = @evidence_counts
      assessed = counts.values.sum
      return if assessed.zero?

      h3 { t("dashboard.preference_evidence.title") }
      p(class: "dashboard-evidence") do
        t("dashboard.preference_evidence.assessed", count: assessed, total: formatted_count(assessed))
      end
      evidence_stats = percentages(counts).map do |source, percentage|
        [ t("dashboard.preference_evidence.#{source}"), percentage ]
      end
      render Shared::StatTiles.new(items: evidence_stats, class_name: "dashboard-evidence-totals", as_percentages: true)
      p(class: "dashboard-evidence") { t("account.preference_evidence_explanation") }
    end

    def quality_ranking_group(direction, qualities)
      div do
        h3 { t("dashboard.qualities.#{direction}") }
        if qualities.present?
          dl(class: "dashboard-quality-scores") do
            qualities.first(TasteProfileSummary::QUALITY_DISPLAY_LIMIT).each do |quality|
              div do
                dt { quality.fetch(:name) }
                dd { "%+d" % quality.fetch(:score) }
              end
            end
          end
        else
          p { t("account.quality_rankings.#{direction}_empty") }
        end
      end
    end
  end
end
