module Ratings
  module TasteProfiling
    class RequestPolicyRefreshes
      def self.enqueue!
        prompt = GenerateTasteProfile.prompt
        TasteProfile.includes(:user).find_each.count do |profile|
          next unless profile.user.active? && profile.current_revision&.synthesis_policy_outdated?(prompt)

          TasteProfileRefreshRequest.mark_pending!(user_id: profile.user_id)
        end
      end
    end
  end
end
