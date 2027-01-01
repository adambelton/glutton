module Ratings
  module TasteProfiling
    class RefreshTasteProfile
      OPERATION_NAME = "refresh taste profile".freeze
      private_constant :OPERATION_NAME

      def self.call(user_id:, context: nil, explicit: false)
        new(user_id:, context:, explicit:).call
      end

      def initialize(user_id:, context:, explicit:)
        @user_id, @context, @explicit = user_id, context, explicit
      end

      def call
        revision, evidence = TasteProfile.with_active_owner(@user_id) do |_, profile|
          [ profile&.current_revision, JournalEvidence.capture(user_id: @user_id) ]
        end
        related = Monitoring::TraceContext.references_for_ratings(evidence.notes.pluck("rating_id"))
        business_operation_id = SecureRandom.uuid
        ActivityMonitoring.operation(OPERATION_NAME, related:, user_id: @user_id,
          business_operation_id:, note_count: evidence.notes.size, expected_failure: method(:expected_outcome)) do |operation|
          if evidence.unchanged?(revision) && (revision.nil? || (!@explicit && current_policy?(revision)))
            operation.record_outcome(ActivityMonitoring::BusinessOutcomes::UNCHANGED)
            next revision
          end

          if evidence.sufficient?
            inference = ObtainTasteProfileInference.new(user_id: @user_id, evidence:)
              .call(business_operation_id:, context: @context)
            operation.record_metadata(profile_inference_id: inference.id)
          end
          synthesis = BuildTasteProfileSynthesis.new(evidence:, inference:).call
          accepted = PublishTasteProfile.call(user_id: @user_id, evidence:, synthesis:)
          operation.record_metadata(profile_revision_id: accepted.id)
          outcome = if accepted == revision
            ActivityMonitoring::BusinessOutcomes::UNCHANGED
          elsif inference&.provenance&.fetch("business_operation_id") == business_operation_id
            ActivityMonitoring::BusinessOutcomes::PUBLISHED
          else
            ActivityMonitoring::BusinessOutcomes::PUBLISHED_WITHOUT_MODEL
          end
          operation.record_outcome(outcome)
          accepted
        end
      end

      private

      def current_policy?(revision)
        BuildTasteProfileSynthesis.current_policy?(revision) &&
          (revision.taste_profile_inference_id.nil? || ObtainTasteProfileInference.current_policy?(revision.taste_profile_inference))
      end

      def expected_outcome(error)
        return unless error.is_a?(Errors::TasteProfileRefreshFailed)
        return ActivityMonitoring::BusinessOutcomes::SUPERSEDED if error.reason == :stale_inputs

        ActivityMonitoring::BusinessOutcomes::REJECTED if error.domain_rejection?
      end
    end
  end
end
