module Views
  module Identity
    class RegistrationUnavailable < ::Views::Base
      def view_template
        page(title: t("identity.registration.pending_title"), narrow: true) do
          p { t("identity.registration.inbox_unavailable") }
          p { t("identity.registration.inbox_guest_progress") }
          p { t("identity.registration.inbox_next_steps") }
          text_link(t("identity.registration.restart"), new_registration_path)
          text_link(t("identity.sessions.sign_in"), new_session_path)
        end
      end
    end
  end
end
