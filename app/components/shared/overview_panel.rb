module Shared
  class OverviewPanel < Base
    def initialize(id:, title:, path: nil, link_description: nil, class_name: nil, layout_target: nil)
      @id, @title, @path, @link_description = id, title, path, link_description
      @class_name, @layout_target = class_name, layout_target
    end

    def view_template
      section(class: [ "dashboard-panel", @class_name ], aria: { labelledby: @id },
        data: { dashboard_layout_target: @layout_target }) do
        h2(id: @id, class: "dashboard-panel-heading") do
          if @path.present?
            a(href: @path, class: "dashboard-workspace-link", aria: { description: @link_description }, title: @link_description) do
              span { @title }
              svg(viewBox: "0 0 24 24", width: 20, height: 20, fill: "none", stroke: "currentColor",
                stroke_width: "1.75", stroke_linecap: "round", stroke_linejoin: "round", aria: { hidden: "true" }) do |icon|
                icon.path(d: "M5 12h14m-6-6 6 6-6 6")
              end
            end
          else
            plain @title
          end
        end
        yield
      end
    end
  end
end
