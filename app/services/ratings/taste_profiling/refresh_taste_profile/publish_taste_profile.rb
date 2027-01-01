module Ratings
  module TasteProfiling
    class RefreshTasteProfile
      class PublishTasteProfile
        def self.call(user_id:, evidence:, synthesis:)
          TasteProfile.with_active_owner(user_id) do |user, profile|
            live = JournalEvidence.capture(user_id:)
            inference = synthesis.fetch(:taste_profile_inference)
            unless live.equivalent?(evidence.notes) && evidence.valid_references?(user_id:) &&
                synthesis.fetch(:processing_policy_version) == BuildTasteProfileSynthesis::VERSION &&
                synthesis.fetch(:journal_references) == evidence.journal_references &&
                current_dependency?(profile, inference, live)
              raise Errors::TasteProfileRefreshFailed.new(reason: :stale_inputs)
            end

            current = profile&.current_revision
            if current.present? && covers?(current, live)
              next current if current.taste_profile_inference_id == inference&.id ||
                (current.profile == synthesis.fetch(:profile) && current.summary == synthesis.fetch(:summary) &&
                  current.annotations == synthesis.fetch(:annotations))

              raise Errors::TasteProfileRefreshFailed.new(reason: :stale_inputs)
            end

            profile ||= TasteProfile.create!(user:)
            revision = profile.publish_revision!(synthesis:)
            RatingQualityScoringRequest.mark_pending!(user:, revision:)
            ScoreRatingQualitiesForUserJob.enqueue!(user_id:, profile_revision_id: revision.id)
            revision
          end
        end

        def self.current_dependency?(profile, inference, live)
          return inference.nil? unless live.sufficient?

          ObtainTasteProfileInference.current_policy?(inference) && profile&.inferences&.exists?(inference.id) &&
            live.equivalent?(inference.evidence)
        end
        private_class_method :current_dependency?

        def self.covers?(current, live)
          return false unless BuildTasteProfileSynthesis.current_policy?(current)

          inference = current.taste_profile_inference
          return inference.nil? && live.unchanged?(current) unless live.sufficient?

          ObtainTasteProfileInference.current_policy?(inference) && live.equivalent?(inference.evidence)
        end
        private_class_method :covers?
      end
    end
  end
end
