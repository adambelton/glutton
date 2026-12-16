module Recommendations
  class MatchScore < Shared::Base
    def initialize(percentage:, tooltip_id: nil)
      @percentage, @tooltip_id = percentage, tooltip_id
    end

    def view_template
      p(class: "recommendation-match", tabindex: ("0" if @tooltip_id.present?), aria: ({ describedby: @tooltip_id } if @tooltip_id.present?)) do
        span(class: "recommendation-match-mark", aria: { hidden: "true" })
        span(class: "recommendation-match-value") { t("recommendations.match.percentage", percentage: @percentage) }
        span(id: @tooltip_id, role: "tooltip") { t("recommendations.match.label") } if @tooltip_id.present?
      end
    end
  end
end
