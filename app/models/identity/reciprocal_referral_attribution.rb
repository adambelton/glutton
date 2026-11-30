module Identity
  class ReciprocalReferralAttribution < ApplicationRecord
    belongs_to :user, class_name: "Identity::UserRegistered", inverse_of: :reciprocal_referral_attribution
    belongs_to :reciprocal_referral, inverse_of: :attributions

    def change_assignment!(referral:, badge_visible:)
      update!(reciprocal_referral: referral, badge_visible:)
    end

    def change_badge_visibility!(visible:)
      update!(badge_visible: visible)
    end
  end
end
