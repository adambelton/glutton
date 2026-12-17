module Ratings
  module QualityScoring
    class EnqueueRatingQualityReassessments
      BATCH_SIZE = 50

      def self.enqueue!
        journal_policy = CheckJournalEvidence.question_policy
        profile_policy = CheckProfileEvidence.question_policy
        assessed_ids = RatingQualityAssessment.joins(:rating_qualities).select(:rating_id)
        counts = { eligible: 0, enqueued: 0 }

        Rating.current.where(id: assessed_ids).find_each(batch_size: BATCH_SIZE) do |rating|
          RatingFilm.transaction(requires_new: true) do
            rating_film = RatingFilm.lock.find_by(id: rating.rating_film_id)
            next unless rating_film&.user&.active? && rating_film.ratings.maximum(:id) == rating.id
            next unless rating.assessment_policies_outdated?(journal_policy:, profile_policy:)

            counts[:eligible] += 1
            next if AssessmentJobs.unfinished_for?(rating.id)

            AssessRatingQualitiesJob.enqueue!(rating.id)
            counts[:enqueued] += 1
          end
        end
        counts
      end
    end
  end
end
