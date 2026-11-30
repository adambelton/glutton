module Admin
  module Users
    class ReferralAttribution < Shared::Base
      def initialize(user:, attribution:, referrals:)
        @user, @attribution, @referrals = user, attribution, referrals
      end

      def view_template
        section(class: "admin-detail-section", aria: { labelledby: "account-referral-admin-heading" }) do
          h2(id: "account-referral-admin-heading") { t("identity.reciprocal_referrals.title") }
          if @referrals.present?
            assignment_form
          else
            p(class: "section-note") { t("identity.reciprocal_referrals.empty") }
            text_link(t("identity.reciprocal_referrals.new"), new_admin_reciprocal_referral_path)
          end
        end
      end

      private

      def assignment_form
        current_referral = @attribution&.reciprocal_referral
        badge_visible = @attribution&.badge_visible?
        baseline = { reciprocal_referral_id: current_referral&.id, referral_badge_visible: ("1" if badge_visible) }
        form_with(url: reciprocal_referral_admin_user_path(@user.id), class: "admin-referral-form",
          data: track_form_changes(baseline:, ignored: [ "expected_referral_id", "expected_badge_visible" ], controller: "referral-assignment",
            action: "reset->referral-assignment#restore", referral_assignment_placeholder_value: copy(:choose))) do
          input(type: :hidden, name: "expected_referral_id", value: current_referral&.id)
          input(type: :hidden, name: "expected_badge_visible", value: (badge_visible ? "1" : "0")) if @attribution.present?
          picker(current_referral)
          div(class: "reciprocal-referral-preview") do
            label do
              input(type: :checkbox, name: "referral_badge_visible", value: "1", checked: badge_visible)
              plain t("identity.reciprocal_referrals.visibility")
            end
          end
          render Shared::ActionRow.new(full_width_on_mobile: true) do
            render Shared::GhostButton.new(type: :reset, class: "ui-action-button") { t("identity.settings.cancel") }
            validated_submit(copy(:apply), class_name: "ui-action-button")
          end
        end
      end

      def picker(current_referral)
        div(class: "ui-field") do
          span(id: "referral-picker-label", class: "admin-referral-field-label") { copy(:referral) }
          details(class: "admin-referral-picker preview-select", data: { referral_assignment_target: "picker",
            action: "keydown.esc->referral-assignment#dismiss click@document->referral-assignment#dismissOutside" }) do
            summary(class: "ui-input", aria: { labelledby: "referral-picker-label referral-picker-selection" },
              data: { referral_assignment_target: "trigger" }) do
              span(id: "referral-picker-selection", data: { referral_assignment_target: "selection" }) do
                current_referral.present? ? preview(current_referral) : plain(copy(:choose))
              end
            end
            fieldset(class: "admin-referral-options preview-select-options", aria: { labelledby: "referral-picker-label" }) do
              @referrals.each do |referral|
                label(class: "preview-select-option") do
                  input(type: :radio, name: "reciprocal_referral_id", value: referral.id, required: true, class: "sr-only",
                    checked: referral == current_referral, data: { action: "change->referral-assignment#update click->referral-assignment#finishClick" })
                  span(class: "admin-referral-option") { preview(referral) }
                end
              end
            end
          end
        end
      end

      def preview(referral)
        render Shared::ReciprocalReferralBadge.new(referral:, preview: true)
      end

      def copy(key)
        t("identity.reciprocal_referrals.assignment.#{key}")
      end
    end
  end
end
