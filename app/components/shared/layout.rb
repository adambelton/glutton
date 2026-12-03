module Shared
  class Layout < Base
    register_value_helper :request

    def initialize(title:, pending_reminder: true)
      @title, @pending_reminder = title, pending_reminder
    end

    def view_template
      user = current_user
      wordmark_path = user.present? ? home_path : root_path
      header = Header.new(user:, title: @title, current_path: request.path, wordmark_path:)

      render Document.new(title: @title) do
        a(href: "#main-content", class: "skip-link") { t("ui.skip") }
        render header
        div(class: "ui-notifications") do
          render Toast.new(message: flash[:notice]) if flash[:notice].present?
          if @pending_reminder
            render Identity::RegistrationReminder.new(registration: current_pending_registration)
          end
          p(role: "alert", class: "ui-alert") { flash[:alert] } if flash[:alert].present?
        end
        div(class: "ui-width ui-content") do
          yield header.heading_in_mobile_navigation?
        end
        render Footer.new(wordmark_path:)
      end
    end
  end
end
