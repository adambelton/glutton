module Ratings
  module TasteProfiling
    class RefreshTasteProfile
      def self.call(user_id:, context: TasteProfileSpecialist.context)
        new(user_id:, context:).call
      end

      def initialize(user_id:, context:)
        @user_id, @context = user_id, context
      end

      def call
        user, current_profile_revision, evidence = with_owner_lock do |viewer|
          [ viewer, TasteProfile.find_by(user: viewer)&.current_revision, capture_evidence ]
        end
        notes = texts_by_film(evidence)
        unchanged = notes == texts_by_film(current_profile_revision&.notes || [])
        policy_outdated = current_profile_revision&.synthesis_policy_outdated?(GenerateTasteProfile.prompt)

        links = Monitoring::TraceContext.links_for_ratings(evidence.pluck("rating_id"))
        business_operation_id = SecureRandom.uuid
        attributes = { ActivityMonitoring::Attributes::USER_ID => @user_id,
          ActivityMonitoring::Attributes::AI_BUSINESS_OPERATION_ID => business_operation_id, ActivityMonitoring::Attributes::RATINGS_NOTE_COUNT => evidence.size }
        superseded = nil
        revision = ActivityMonitoring.trace_operation("refresh taste profile", links:, attributes:) do |span|
          if unchanged && !policy_outdated
            span&.set_outcome(ActivityMonitoring::ProfileRefreshOutcomes::UNCHANGED)
            next current_profile_revision
          end

          previous_profile_basis = current_profile_revision&.incremental_synthesis_basis unless policy_outdated
          generation = GenerateTasteProfile.new(evidence:, previous_profile_basis:)
          generation.call(user:, business_operation_id:, context: @context)
          revision = record_and_apply(current_profile_revision:, generation:)
          span&.set_profile_revision_id(revision.id)
          span&.set_profile_synthesis_id(revision.taste_profile_synthesis_id)
          span&.set_outcome(generation.result["synthesis"].present? ? ActivityMonitoring::Outcomes::PUBLISHED : ActivityMonitoring::ProfileRefreshOutcomes::PUBLISHED_WITHOUT_MODEL)
          revision
        rescue Errors::TasteProfileRefreshFailed => error
          raise unless error.reason == :stale_inputs

          span&.set_outcome(ActivityMonitoring::AssessmentOutcomes::SUPERSEDED)
          superseded = error
          nil
        end
        raise superseded if superseded.present?

        revision
      end

      private

      def with_owner_lock
        TasteProfile.transaction(requires_new: true) do
          user = Identity::User.lock.find_by(id: @user_id)
          raise Identity::Errors::Unavailable unless user&.active?

          yield user
        end
      end

      def capture_evidence
        Rating.current.joins(rating_film: :film).where.not(notes: nil)
          .where(rating_films: { user_id: @user_id }).order(:id)
          .pluck("ratings.id", "films.id", "films.title", "films.release_date", "ratings.notes", "films.wikipedia_context")
          .map do |rating_id, film_id, title, release_date, text, context|
            { "rating_id" => rating_id, "film_id" => film_id,
              "film_title" => title, "film_release_date" => release_date&.iso8601, "text" => text,
              "source_paragraphs" => context.fetch("source_paragraphs", []),
              "source_revision_id" => context["revision_id"], "source_revision_url" => context["revision_url"] }
          end
      end

      def texts_by_film(evidence)
        evidence.group_by { |note| note.fetch("film_id") }.transform_values { |note| note.pluck("text") }
      end

      def synthesis_evidence(evidence)
        evidence.index_by { |note| note.fetch("film_id") }.transform_values do |note|
          note.except("rating_id", "film_release_date")
        end
      end

      def record_and_apply(current_profile_revision:, generation:)
        with_owner_lock do |user|
          taste_profile = TasteProfile.find_by(user:)
          unless taste_profile&.current_revision&.id == current_profile_revision&.id &&
              synthesis_evidence(capture_evidence) == synthesis_evidence(generation.result.fetch("evidence"))
            raise Errors::TasteProfileRefreshFailed.new(reason: :stale_inputs)
          end

          taste_profile ||= TasteProfile.create!(user:)
          synthesis = TasteProfileSynthesis.record!(taste_profile:, generation:)
          revision = taste_profile.publish_revision!(synthesis:)
          RatingQualityReassessmentRequest.mark_pending!(user:, revision:)
          ReassessRatingQualitiesJob.enqueue!(user_id: user.id, profile_revision_id: revision.id)
          revision
        end
      end
    end
  end
end
