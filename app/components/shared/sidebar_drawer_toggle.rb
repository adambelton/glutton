module Shared
  class SidebarDrawerToggle < Base
    def initialize(label:, controls:, text: nil)
      @label, @controls, @text = label, controls, text
    end

    def view_template
      classes = [ "sidebar-drawer-toggle", ("sidebar-drawer-toggle-labelled" if @text.present?) ]
      render IconButton.new(type: :button, variant: :plain, class: classes, tooltip: (@label if @text.blank?),
        aria: { label: @label, controls: @controls, expanded: "false" },
        data: { sidebar_drawer_target: "toggle", action: "sidebar-drawer#toggle" }) do
        span { @text } if @text.present?
        svg(viewBox: "0 0 24 24", width: "20", height: "20", fill: "none", stroke: "currentColor",
          stroke_width: "1.75", stroke_linecap: "round", stroke_linejoin: "round", aria: { hidden: true }) do |icon|
          icon.path(d: "m6 9 6 6 6-6")
        end
      end
    end
  end
end
