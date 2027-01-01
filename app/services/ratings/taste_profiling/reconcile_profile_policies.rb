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
          next unless (scope != "processing" && inference_due?(profile, revision)) ||
            (scope != "inference" && !RefreshTasteProfile::BuildTasteProfileSynthesis.current_policy?(revision))

          eligible_user_ids.add(profile.user_id)
          enqueued += 1 if RefreshTasteProfileJob.enqueue!(user_id: profile.user_id) == :queued
        end

        TasteProfileRefreshRequest.includes(:user).find_each do |request|
          next unless request.user&.active? && eligible_user_ids.add?(request.user_id)

          enqueued += 1 if RefreshTasteProfileJob.enqueue!(user_id: request.user_id) == :queued
        end

        { eligible: eligible_user_ids.size, enqueued: }
      end

      def self.inference_due?(profile, revision)
        inference = revision.taste_profile_inference
        return false if RefreshTasteProfile::ObtainTasteProfileInference.current_policy?(inference)

        # A superseded inference may now require clearing. Without an inference,
        # use current journals to decide whether a baseline is applicable.
        inference.present? || RefreshTasteProfile::JournalEvidence.capture(user_id: profile.user_id).sufficient?
      end
      private_class_method :inference_due?
    end
  end
end
