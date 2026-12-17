module Ratings
  module QualityScoring
    class AssessmentJobs
      def self.unfinished_for?(rating_id)
        for_ratings([ rating_id.to_s ]).unfinished.exists?
      end

      def self.states_for(rating_ids)
        return {} if rating_ids.empty?

        for_ratings(rating_ids.map(&:to_s))
          .order(Arel.sql("finished_at DESC NULLS FIRST"), created_at: :desc, id: :desc)
          .each_with_object({}) do |job, states|
            rating_id = job.serialized_params.fetch("arguments").first
            states[rating_id] ||= state(job)
          end
      end

      def self.current_work_for(user_id:, since:)
        return { quality_state: nil } if since.blank?

        recent_jobs = GoodJob::Job.where(created_at: since..)
        rating_ids = Rating.current_for_user(user_id).select("ratings.id::text")
        assessments = for_ratings(rating_ids).merge(recent_jobs)
        reassessments = recent_jobs.where(job_class: ReassessRatingQualitiesJob.name)
          .where("serialized_params #>> '{arguments,0}' = ?", user_id.to_s)
        outstanding = assessments.or(reassessments.where(
          "serialized_params #>> '{arguments,1}' IN (?)",
          RatingQualityReassessmentRequest.where(user_id:).select("taste_profile_revision_id::text")
        )).unfinished
        job = outstanding.running.includes_advisory_locks.find(&:running?)
        job ||= outstanding.order(created_at: :desc, id: :desc).first
        job ||= assessments.or(reassessments).finished.order(finished_at: :desc, id: :desc).first
        return { quality_state: nil } unless job.present?

        title, release_date = assessed_film(job, user_id:)
        { quality_state: state(job), quality_film: title, quality_release_date: release_date }
      end

      def self.for_ratings(rating_ids)
        GoodJob::Job.where(job_class: AssessRatingQualitiesJob.name)
          .where("serialized_params #>> '{arguments,0}' IN (?)", rating_ids)
      end

      def self.state(job)
        return :processing if job.finished_at.nil?

        job.discarded? ? :failed : :complete
      end

      def self.assessed_film(job, user_id:)
        return unless job.job_class == AssessRatingQualitiesJob.name

        rating_id = job.serialized_params.fetch("arguments").first
        Rating.current_for_user(user_id).where(id: rating_id).joins(rating_film: :film).pick("films.title", "films.release_date")
      end
      private_class_method :for_ratings, :state, :assessed_film
    end
  end
end
