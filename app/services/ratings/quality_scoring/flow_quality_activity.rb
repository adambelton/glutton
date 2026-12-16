module Ratings
  module QualityScoring
    class FlowQualityActivity
      def self.call(user_id:, since:, rating_ids:)
        new(user_id:, since:).call(rating_ids:)
      end

      def initialize(user_id:, since:)
        @user_id, @since = user_id, since
      end

      def call(rating_ids:)
        AssessmentJobs.current_work_for(user_id: @user_id, since: @since)
          .merge(quality_change_groups: quality_change_groups(rating_ids))
      end

      def changes_for_assessment(assessment_id:)
        return if @since.blank? || assessment_id.blank?

        scores = RatingQuality.joins(:rating_quality_assessment, rating: :rating_film)
          .where(rating_quality_assessment_id: assessment_id, rating_films: { user_id: @user_id },
            rating_quality_assessments: { created_at: @since.. })
          .includes(:quality, :rating).to_a
        return if scores.empty?

        film_id = scores.first.rating.rating_film_id
        RatingQualityChanges.between(previous_scores_by_film([ film_id ]).fetch(film_id, []), scores)
      end

      private

      def quality_change_groups(rating_ids)
        return [] if @since.blank? || rating_ids.empty?

        recent = RatingQuality.current_rating_qualities_for_user(user_id: @user_id)
          .where(rating_id: rating_ids, rating_quality_assessment_id: RatingQualityAssessment.where(created_at: @since..).select(:id))
          .includes(:quality, :rating)
          .order(rating_quality_assessment_id: :desc)
        scores_by_rating = recent.group_by(&:rating)
        return [] if scores_by_rating.empty?

        previous = previous_scores_by_film(scores_by_rating.keys.map(&:rating_film_id))
        scores_by_rating.map do |rating, scores|
          changes = RatingQualityChanges.between(previous.fetch(rating.rating_film_id, []), scores)

          { rating_id: rating.id, assessment_id: scores.first.rating_quality_assessment_id, changes: }
        end
      end

      def previous_scores_by_film(film_ids)
        previous_assessments = RatingQuality.joins(:rating, :rating_quality_assessment)
          .where(ratings: { rating_film_id: film_ids }, rating_quality_assessments: { created_at: ...@since })
          .select("DISTINCT ON (ratings.rating_film_id) rating_qualities.rating_quality_assessment_id")
          .order("ratings.rating_film_id, ratings.id DESC, rating_qualities.rating_quality_assessment_id DESC")
        RatingQuality.where(rating_quality_assessment_id: previous_assessments).includes(:rating, :quality)
          .group_by { |score| score.rating.rating_film_id }
      end
    end
  end
end
