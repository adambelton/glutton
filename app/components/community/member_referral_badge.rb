module Community
  class MemberReferralBadge < Shared::Base
    def initialize(community_user:, prominent: false)
      @community_user, @prominent = community_user, prominent
    end

    def view_template
      attribution = @community_user.user.reciprocal_referral_attribution
      return unless attribution&.badge_visible?

      render Shared::ReciprocalReferralBadge.new(referral: attribution.reciprocal_referral, prominent: @prominent)
    end
  end
end
