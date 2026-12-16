module Shared
  class IconButton < RubyUI::Button
    def initialize(href: nil, tooltip: nil, data: nil, **attrs)
      @href = href
      if tooltip.present?
        attrs[:class] = [ attrs[:class], "ui-icon-tooltip" ]
        data = data.to_h.merge(tooltip:)
      end
      super(icon: true, data:, **attrs)
    end

    def view_template(&block)
      if @href.present?
        a(href: @href, **attrs.except(:type), &block)
      else
        super
      end
    end
  end
end
