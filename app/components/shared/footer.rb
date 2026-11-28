module Shared
  class Footer < Base
    def view_template
      footer(class: "ui-footer") do
        nav(class: "ui-width", aria: { label: t("ui.footer.navigation") }) do
          a(href: about_path) { t("identity.about.title") }
          a(href: about_path(anchor: "contact")) { t("identity.about.contact.title") }
          a(href: terms_of_service_path) { t("identity.terms_of_service.title") }
          a(href: privacy_notice_path) { t("identity.privacy_notice.title") }
          a(href: community_code_of_conduct_path) { t("community.conduct.title") }
        end
        p(class: "ui-width ui-footer-copyright") { t("ui.footer.copyright", year: Date.current.year) }
      end
    end
  end
end
