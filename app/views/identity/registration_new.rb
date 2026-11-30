module Views
  module Identity
    class RegistrationNew < ::Views::Base
      def initialize(registration:, referral: nil, badge_visible: false)
        @registration, @referral, @badge_visible = registration, referral, badge_visible
      end

      def view_template
        terms_version = ::Identity::TermsOfService.current.version
        privacy_notice_version = ::Identity::PrivacyNotice.current.version
        page(title: t("identity.registration.title"), narrow: true,
          back_to: browsing_path, back_label: t("identity.entry.back")) do
          p { t("identity.registration.explanation") }
          errors(@registration.errors.full_messages)
          form_with(url: registration_path, scope: :registration, data: form_validation) do
            input(type: :hidden, name: "registration[terms_version]", value: terms_version)
            input(type: :hidden, name: "registration[privacy_notice_version]", value: privacy_notice_version)
            field(name: "registration[email_address]", id: "registration_email_address", label: t("identity.sessions.email"), type: :email, value: @registration.email_address, required: true, autocomplete: "email")
            field(name: "registration[password]", id: "registration_password", label: t("identity.sessions.password"), type: :password, required: true, autocomplete: "new-password")
            field(name: "registration[password_confirmation]", id: "registration_password_confirmation", label: t("identity.registration.password_confirmation"), type: :password, required: true, autocomplete: "new-password")
            label(for: "registration_terms_accepted", class: "registration-terms") do
              input(type: :checkbox, id: "registration_terms_accepted", name: "registration[terms_accepted]", value: "1", required: true)
              span { t("identity.registration.terms_acceptance") }
            end
            if @referral.present?
              fieldset(class: "referral-registration") do
                legend { t("identity.reciprocal_referrals.title") }
                input(type: :hidden, name: "registration[referral_preview_id]", value: @referral.id)
                render ::Identity::ReferralBadgeChoice.new(referral: @referral, visible: @badge_visible,
                  name: "registration[referral_badge_visible]", registration: true)
              end
            end
            validated_submit(t("identity.registration.submit"))
          end
          div(class: "registration-policies") do
            text_link(t("identity.terms_of_service.title"), terms_of_service_path)
            text_link(t("identity.privacy_notice.title"), privacy_notice_path)
          end
          div(class: "ui-secondary-links") do
            text_link(t("identity.sessions.sign_in"), new_session_path)
          end
        end
      end
    end
  end
end
