module Ratings
  module QualityScoring
    class EnqueueRatingQualityReassessments
      BATCH_SIZE = 50

      def self.enqueue!
        journal_policy = CheckJournalEvidence.question_policy
        profile_policy = CheckProfileEvidence.question_policy
        assessed_ids = RatingQualityAssessment.joins(:rating_qualities).select(:rating_id)
        Rating.current.where(id: assessed_ids).includes(rating_film: :user).find_each(batch_size: BATCH_SIZE).count do |rating|
          next unless rating.rating_film.user.active? && rating.assessment_policies_outdated?(journal_policy:, profile_policy:)

          AssessRatingQualitiesJob.enqueue!(rating.id)
        end
      end
    end
  end
end
