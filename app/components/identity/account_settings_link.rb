module Identity
  class AccountSettingsLink < Shared::Base
    def view_template
      a(href: account_settings_path, class: "ui-header-account", aria: { label: t("account.title") }) do
        svg(viewBox: "0 0 24 24", fill: "none", stroke: "currentColor", stroke_width: "1.75",
          stroke_linecap: "round", stroke_linejoin: "round", aria: { hidden: true }) do |icon|
          icon.circle(cx: "12", cy: "8", r: "3.5")
          icon.path(d: "M4.5 20v-1a5 5 0 0 1 5-5h5a5 5 0 0 1 5 5v1")
        end
      end
    end
  end
end
