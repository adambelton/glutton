module Ratings
  class QualityMovement < Shared::Base
    def initialize(delta:)
      @delta = delta
    end

    def view_template
      direction = @delta.positive? ? :increase : :decrease
      span(class: "quality-score-delta", data: { direction: }, aria: { hidden: true }) do
        svg(viewBox: "0 0 16 16", width: "14", height: "14", fill: "none", stroke: "currentColor",
          stroke_width: "1.5", stroke_linecap: "round", stroke_linejoin: "round") do |icon|
          icon.path(d: @delta.positive? ? "M8 12V4m-3 3 3-3 3 3" : "M8 4v8m-3-3 3 3 3-3")
        end
        plain t("ratings.activity.quality_delta.#{direction}", points: @delta.abs)
      end
      span(class: "sr-only") { t("ratings.activity.quality_change.#{direction}", count: @delta.abs) }
    end
  end
end
