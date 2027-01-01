module Ratings
  module TasteProfiling
    class ReconcileProfilePolicies
      def self.enqueue!(scope: "all")
        raise ArgumentError, "Choose a Profile reconciliation scope" unless %w[all inference processing].include?(scope)

        eligible_user_ids = Set.new
        enqueued = 0

        TasteProfile.includes(:user).find_each do |profile|
          revision = profile.current_revision
          next unless profile.user&.active? && revision.present?
          synthesis = revision.taste_profile_synthesis
          inference = synthesis&.taste_profile_inference
          next unless (scope != "processing" && !revision.cleared? && !RefreshTasteProfile::ObtainTasteProfileInference.current_policy?(inference)) ||
            (scope != "inference" && !RefreshTasteProfile::BuildTasteProfileSynthesis.current_policy?(synthesis))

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
