module Ratings
  module TasteProfiling
    class RefreshTasteProfile
      class PublishTasteProfile
        def self.call(user_id:, synthesis:)
          TasteProfile.with_active_owner(user_id) do |user, profile|
            candidate = profile&.syntheses&.find_by(id: synthesis.id)
            live = JournalEvidence.capture(user_id:)
            unless candidate.present? && current_policy?(candidate, live) && live.equivalent?(candidate.evidence) &&
                JournalEvidence.new(candidate.evidence).valid_references?(user_id:)
              raise Errors::TasteProfileRefreshFailed.new(reason: :stale_inputs)
            end

            current = profile.current_revision
            next current if current&.taste_profile_synthesis_id == candidate.id

            if current.present? && current_policy?(current.taste_profile_synthesis, live) &&
                live.equivalent?(current.taste_profile_synthesis.evidence)
              next current if current.profile == candidate.profile &&
                current.summary == candidate.summary && current.annotations == candidate.annotations

              raise Errors::TasteProfileRefreshFailed.new(reason: :stale_inputs)
            end

            revision = profile.publish_revision!(synthesis: candidate)
            RatingQualityScoringRequest.mark_pending!(user:, revision:)
            ScoreRatingQualitiesForUserJob.enqueue!(user_id:, profile_revision_id: revision.id)
            revision
          end
        end

        def self.current_policy?(synthesis, live)
          return false unless BuildTasteProfileSynthesis.current_policy?(synthesis)

          inference = synthesis.taste_profile_inference
          return inference.nil? unless live.sufficient?

          ObtainTasteProfileInference.current_policy?(inference)
        end
        private_class_method :current_policy?
      end
    end
  end
end
