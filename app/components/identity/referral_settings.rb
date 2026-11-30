module Identity
  class ReferralSettings < Shared::Base
    def initialize(attribution:, username:)
      @referral = attribution.reciprocal_referral
      @visible = attribution.badge_visible?
      @username = username
    end

    def view_template
      section(aria: { labelledby: "account-referral-heading" }) do
        div(class: "account-settings-row") do
          div(class: "account-settings-field") do
            strong(id: "account-referral-heading") { t("identity.reciprocal_referrals.title") }
            p { t(@visible ? "identity.reciprocal_referrals.shown" : "identity.reciprocal_referrals.hidden") }
            div(class: "reciprocal-referral-byline") do
              strong { @username } if @username.present?
              render Shared::ReciprocalReferralBadge.new(referral: @referral, preview: true)
            end
          end
          visibility_dialog
        end
      end
    end

    private

    def visibility_dialog
      title = t("identity.reciprocal_referrals.change_visibility")
      div(data: { controller: "confirmation-dialog" }) do
        render Shared::GhostButton.new(class: "ui-action-button", aria: { haspopup: "dialog" },
          data: { action: "confirmation-dialog#open" }) { title }
        tag(:dialog, class: "ui-card ui-confirmation-dialog", aria: { labelledby: "account-referral-dialog-title" },
          data: { confirmation_dialog_target: "dialog", action: "turbo:before-cache@document->confirmation-dialog#close" }) do
          h2(id: "account-referral-dialog-title") { title }
          baseline = { referral_badge_visible: @visible ? [ "0", "1" ] : "0" }
          form_with(url: account_referral_badge_path, method: :patch, data: track_form_changes(baseline:)) do
            render ReferralBadgeChoice.new(referral: @referral, visible: @visible, name: "referral_badge_visible", username: @username)
            render Shared::ActionRow.new do
              render Shared::GhostButton.new(class: "ui-action-button",
                data: { action: "confirmation-dialog#close" }) { t("identity.settings.cancel") }
              validated_submit(t("identity.reciprocal_referrals.save_visibility"), class_name: "ui-action-button")
            end
          end
        end
      end
    end
  end
end
