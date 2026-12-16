module Shared
  class Footer < Base
    def initialize(wordmark_path:)
      @wordmark_path = wordmark_path
    end

    def view_template
      footer(class: "ui-footer") do
        a(href: @wordmark_path, class: "ui-footer-mark", aria: { label: t("ui.wordmark") })
        div(class: "ui-width ui-footer-inner") do
          nav(aria: { label: t("ui.footer.navigation") }) do
            a(href: about_path) { t("identity.about.title") }
            a(href: about_path(anchor: "contact")) { t("identity.about.contact.title") }
            a(href: terms_of_service_path) { t("identity.terms_of_service.title") }
            a(href: privacy_notice_path) { t("identity.privacy_notice.title") }
          end
          p(class: "ui-footer-copyright") { t("ui.footer.copyright", year: Date.current.year) }
        end
      end
    end
  end
end
