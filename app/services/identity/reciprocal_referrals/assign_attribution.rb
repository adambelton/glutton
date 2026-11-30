module Identity
  module ReciprocalReferrals
    class AssignAttribution
      def self.call(user_id:, referral_id:, expected_referral_id:, expected_badge_visible:, badge_visible:, actor_user_id:, actor_session_id:)
        User.transaction do
          accounts = User.where(id: [ actor_user_id, user_id ]).order(:id).lock.index_by(&:id)
          actor = accounts[actor_user_id]
          unless actor&.superuser? && Session.exists?(id: actor_session_id, user_id: actor.id)
            raise Errors::SuperuserRequired
          end

          account = accounts[user_id] || raise(Errors::Unavailable)

          referral = ReciprocalReferral.lock.find_by(id: referral_id) || raise(Errors::ReciprocalReferralUnavailable)
          account.attribute_reciprocal_referral!(referral:, badge_visible:, expected_referral_id:, expected_badge_visible:)
        end
      end
    end
  end
end
