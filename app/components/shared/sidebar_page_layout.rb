module Shared
  class SidebarPageLayout < Base
    def initialize(title:, sidebar: nil, sidebar_label: nil, sidebar_drawer: false, back_to: nil, back_label: nil)
      @title = title
      @sidebar, @sidebar_label, @sidebar_drawer = sidebar, sidebar_label, sidebar_drawer
      @back_to, @back_label = back_to, back_label
    end

    def view_template
      render Layout.new(title: @title) do |heading_in_mobile_navigation|
        header(class: "ui-page-heading sidebar-page-heading") do
          h1(class: ("ui-heading-in-mobile-navigation" if heading_in_mobile_navigation)) { @title }
          text_link(@back_label, @back_to) if @back_to.present?
        end
        div(class: [ "sidebar-page-layout", ("page-with-sidebar" if @sidebar.present?) ]) do
          sidebar if @sidebar.present? && @sidebar_drawer
          main(id: "main-content", class: "sidebar-page-main", tabindex: "-1") do
            div(class: "sidebar-page-main-content") { yield }
          end
          sidebar if @sidebar.present? && !@sidebar_drawer
        end
      end
    end

    private

    def sidebar
      controllers = [ "viewport-sidebar", ("sidebar-drawer" if @sidebar_drawer) ].compact.join(" ")
      data = { controller: controllers }
      if @sidebar_drawer
        data[:action] = "turbo:frame-load->sidebar-drawer#sync click@document->sidebar-drawer#dismissOutside " \
                        "keydown.esc->sidebar-drawer#dismissWithKeyboard"
      end
      aside(id: "page-sidebar", class: "ui-card page-sidebar", tabindex: "0", aria: { label: @sidebar_label }, data:) do
        render @sidebar
      end
    end
  end
end
