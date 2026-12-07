module Shared
  class QualityBreakdownGrid < Base
    def initialize(qualities:, scored: false)
      @categories = qualities.group_by { |quality| quality.fetch(:category) }.sort
      @scored = scored
      @has_movements = qualities.any? { |quality| quality[:movement].present? }
    end

    def view_template
      if @scored
        div(class: "scored-quality-breakdown") do
          quality_table
          grouped_qualities
        end
      else
        quality_table
      end
    end

    private

    def quality_table
      table(class: "quality-breakdown-grid") do
        thead do
          tr do
            th(scope: "col") { t("ui.quality_breakdown.category") }
            if @scored
              th(scope: "col") { t("ui.quality_breakdown.positive") }
              th(scope: "col") { t("ui.quality_breakdown.negative") }
            else
              th(scope: "col") { t("ui.quality_breakdown.qualities") }
            end
          end
        end
        tbody do
          @categories.each do |category, entries|
            tr do
              th(scope: "row") { category }
              if @scored
                positive, negative = entries.partition { |quality| quality.fetch(:score).positive? }
                quality_cell(positive)
                quality_cell(negative)
              else
                quality_cell(entries)
              end
            end
          end
        end
      end
    end

    def grouped_qualities
      div(class: "quality-breakdown-groups", data: { movements: @has_movements.to_s }) do
        @categories.each do |category, entries|
          details_by_category(category, entries)
        end
      end
    end

    def details_by_category(category, entries)
      section(class: "quality-breakdown-group", aria: { label: category }) do
        h3 { category }
        quality_items(entries)
      end
    end

    def quality_cell(qualities)
      td { quality_items(qualities) }
    end

    def quality_items(qualities)
      qualities.sort_by { |quality| [ -quality[:score].to_i.abs, quality.fetch(:name) ] }.each do |quality|
        render ProfileQualityExpansionItem.new(quality:, movement: quality[:movement])
      end
    end
  end
end
