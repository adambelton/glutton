module Ratings
  class TasteProfileSummary < Shared::Base
    QUALITY_DISPLAY_LIMIT = 5

    def initialize(profile:, heading: :h3, show_rankings: true)
      @profile = profile
      @heading = heading
      @show_rankings = show_rankings
    end

    def view_template
      profile_content
      quality_rankings if @show_rankings
    end

    private

    def quality_rankings
      rankings = @profile.fetch(:quality_rankings)
      div(class: "profile-quality-rankings") do
        quality_list(:top, rankings.fetch(:top))
        quality_list(:bottom, rankings.fetch(:bottom))
      end
    end

    def quality_list(kind, qualities)
      section(aria: { labelledby: "#{kind}-qualities-heading" }) do
        tag(@heading, id: "#{kind}-qualities-heading") { t("account.quality_rankings.#{kind}", count: QUALITY_DISPLAY_LIMIT) }
        if qualities.empty?
          p { t("account.quality_rankings.#{kind}_empty") }
        else
          ul(class: "profile-quality-list", role: "list") do
            qualities.first(QUALITY_DISPLAY_LIMIT).each { |quality| li { render Shared::ProfileQualityExpansionItem.new(quality:) } }
          end
        end
      end
    end

    def profile_content
      section(aria: { labelledby: "profile-summary-heading" }) do
        tag(@heading, id: "profile-summary-heading") { t("account.summary") }
        if @profile[:profile].present?
          div(class: "profile-narrative") { @profile.fetch(:profile) }
        elsif @profile[:insufficient_evidence]
          p { t("account.insufficient_profile_evidence") }
        else
          p { t("account.empty") }
        end
      end
    end
  end
end
