module Shared
  class ProfileQualityExpansionItem < Base
    def initialize(quality:, movement: nil)
      @quality = quality
      @movement = movement
    end

    def view_template
      details(class: "profile-quality-item") do
        summary do
          span(class: "profile-quality-name") { @quality.fetch(:name) }
          score = @quality[:score]
          if score.present?
            span(class: "profile-quality-score", data: { sign: (score <=> 0) }) { score.positive? ? "+#{score}" : score.to_s }
          end
          render @movement.call if @movement.present?
        end
        p { @quality.fetch(:definition).presence || t("account.quality_rankings.definition_unavailable") }
      end
    end
  end
end
