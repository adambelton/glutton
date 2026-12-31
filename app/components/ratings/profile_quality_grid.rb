module Ratings
  class ProfileQualityGrid < Shared::Base
    RESULTS_ID = "profile-quality-results".freeze

    def initialize(qualities:, scope:, options:, update:)
      @qualities, @scope, @options, @update = qualities, scope, options, update
    end

    def view_template
      section(id: "profile-quality-scores", aria: { labelledby: "profile-quality-scores-heading" }) do
        div(class: "profile-quality-heading") do
          h2(id: "profile-quality-scores-heading") { t("account.quality_breakdown.title") }
          scope_filter
        end
        tag(:turbo_frame, id: RESULTS_ID) do
          if @qualities.empty?
            key = @scope == "changed" ? :no_changes : :empty
            p { t("account.quality_breakdown.#{key}") }
          else
            breakdown
          end
        end
      end
    end

    private

    def scope_filter
      form(action: glutton_profile_path, method: "get", class: "profile-quality-filter",
        data: { turbo_frame: RESULTS_ID, controller: "submit-on-change" }) do
        @update.to_h.each { |name, value| input(type: "hidden", name: name.to_s, value:) }
        label(for: "profile-quality-scope") { t("account.quality_breakdown.filter") }
        select(id: "profile-quality-scope", name: "qualities", class: "ui-input",
          data: { action: "change->submit-on-change#submit" }) do
          @options.each do |scope|
            option(value: scope, selected: @scope == scope) do
              if %w[all changed].include?(scope)
                t("account.quality_breakdown.#{scope}")
              else
                t("account.quality_breakdown.limit", count: scope.to_i)
              end
            end
          end
        end
        noscript { button(type: "submit", class: "ui-action-button") { t("ui.apply") } }
      end
    end

    def breakdown
      entries = @qualities.map do |quality|
        if quality[:delta].present?
          quality.merge(movement: -> { QualityMovement.new(delta: quality.fetch(:delta)) })
        else
          quality
        end
      end
      zero_totals, directional = entries.partition { |quality| quality.fetch(:score).zero? }
      render Shared::QualityBreakdownGrid.new(qualities: directional, scored: true) if directional.any?
      if zero_totals.any?
        details(class: "profile-zero-totals", open: zero_totals.any? { |quality| quality[:delta].present? }) do
          summary { t("account.quality_breakdown.neutral") }
          render Shared::QualityBreakdownGrid.new(qualities: zero_totals)
        end
      end
    end
  end
end
