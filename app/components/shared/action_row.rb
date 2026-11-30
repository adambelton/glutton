module Shared
  class ActionRow < Base
    def initialize(full_width: false, full_width_on_mobile: false, layout: :fixed, class_name: nil, **attrs)
      @full_width = full_width
      @full_width_on_mobile = full_width_on_mobile
      @layout, @class_name, @attrs = layout, class_name, attrs
    end

    def view_template(&)
      layout_class = @layout == :film ? "film-actions" : "ui-actions ui-actions-fixed justify-end"
      div(class: [ layout_class, ("ui-actions-full" if @full_width),
        ("ui-actions-mobile-full" if @full_width_on_mobile), @class_name ], **@attrs, &)
    end
  end
end
