module Ratings
  module TasteProfiling
    class RequestPolicyRefreshes
      def self.enqueue!
        prompt = GenerateTasteProfile.prompt
        counts = { eligible: 0, requested: 0 }

        TasteProfile.find_each do |profile|
          TasteProfile.transaction(requires_new: true) do
            user = Identity::User.lock.find_by(id: profile.user_id)
            next unless user&.active?
            next unless TasteProfile.find_by(user:)&.current_revision&.synthesis_policy_outdated?(prompt)

            counts[:eligible] += 1
            counts[:requested] += 1 if TasteProfileRefreshRequest.request_unless_pending!(user_id: user.id)
          end
        end
        pending = TasteProfileRefreshRequest.includes(:user).find_each.any? { |request| request.user.active? }
        counts.merge(sweep: pending ? RefreshTasteProfilesJob.enqueue_sweep! : :not_needed)
      end
    end
  end
end
