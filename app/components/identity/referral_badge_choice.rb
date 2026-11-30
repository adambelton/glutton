module Identity
  class ReferralBadgeChoice < Shared::Base
    def initialize(referral:, visible:, name:, username: nil, registration: false)
      @referral, @visible, @name, @username, @registration = referral, visible, name, username, registration
    end

    def view_template
      div(class: "reciprocal-referral-preview") do
        p { t("identity.reciprocal_referrals.recognised", name: @referral.badge_text) } if @registration
        p { t("identity.reciprocal_referrals.purpose") }
        div(class: "reciprocal-referral-byline") do
          strong { @username } if @username.present?
          render Shared::ReciprocalReferralBadge.new(referral: @referral, preview: true)
        end
        p { t("identity.reciprocal_referrals.choice", name: @referral.badge_text) }
        input(type: :hidden, name: @name, value: "0")
        label do
          input(type: :checkbox, name: @name, value: "1", checked: @visible)
          plain " "
          plain t("identity.reciprocal_referrals.visibility")
        end
      end
    end
  end
end
