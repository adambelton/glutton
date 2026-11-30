module Community
  class MemberBylineName < Shared::Base
    def initialize(community_user:, linked: true)
      @community_user, @linked = community_user, linked
    end

    def view_template
      name = @community_user.community_username.presence || t("community.curations.member")
      span(class: "reciprocal-referral-byline") do
        strong do
          if @linked
            a(href: community_member_path(@community_user), class: "community-profile-link", data: { turbo_frame: "_top" }) { name }
          else
            plain name
          end
        end
        render MemberReferralBadge.new(community_user: @community_user)
      end
    end
  end
end
