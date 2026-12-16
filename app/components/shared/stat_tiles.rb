module Shared
  class StatTiles < Base
    include NumberFormatting

    def initialize(items:, class_name: nil, as_percentages: false)
      @items, @class_name, @as_percentages = items, class_name, as_percentages
    end

    def view_template
      dl(class: [ "dashboard-totals", @class_name ]) do
        @items.each do |label, value, path|
          div do
            dt { path.present? ? text_link(label, path) : plain(label) }
            dd { @as_percentages ? formatted_percentage(value) : formatted_count(value) }
          end
        end
      end
    end
  end
end
