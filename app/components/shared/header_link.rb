module Shared
  class HeaderLink < Base
    def initialize(href:, label:)
      @href = href
      @label = label
    end

    def view_template
      a(href: @href) { @label }
    end
  end
end
