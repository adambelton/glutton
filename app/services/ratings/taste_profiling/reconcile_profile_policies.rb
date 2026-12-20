module Ratings
  module TasteProfiling
    class ReconcileProfilePolicies
      def self.enqueue!
        prompt = TasteProfileSpecialist.prompt_policy
        eligible_user_ids = Set.new
        enqueued = 0

        TasteProfile.includes(:user).find_each do |profile|
          next unless profile.user&.active? && profile.current_revision&.synthesis_policy_outdated?(prompt)

          eligible_user_ids.add(profile.user_id)
          enqueued += 1 if RefreshTasteProfileJob.enqueue!(user_id: profile.user_id) == :queued
        end

        TasteProfileRefreshRequest.includes(:user).find_each do |request|
          next unless request.user&.active? && eligible_user_ids.add?(request.user_id)

          enqueued += 1 if RefreshTasteProfileJob.enqueue!(user_id: request.user_id) == :queued
        end

        { eligible: eligible_user_ids.size, enqueued: }
      end
    end
  end
end
