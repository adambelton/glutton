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
        ScoringJobs.current_work_for(user_id: @user_id, since: @since)
          .merge(quality_change_groups: quality_change_groups(rating_ids))
      end

      def changes_for_score_set(score_set_id:)
        return if @since.blank? || score_set_id.blank?

        set = RatingQualitySet.joins(rating: :rating_film).where(rating_films: { user_id: @user_id },
          comparison_at: @since..).find_by(id: score_set_id)
        return unless set.present?

        rating_film_id = set.rating.rating_film_id
        RatingQualityChanges.between(previous_scores_by_rating_film([ rating_film_id ]).fetch(rating_film_id, []), set.rating_qualities.includes(:quality))
      end

      private

      def quality_change_groups(rating_ids)
        return [] if @since.blank? || rating_ids.empty?

        current = Rating.current_for_user(@user_id).where(id: rating_ids)
        recent = RatingQualitySet.where(id: current.select(:current_rating_quality_set_id), comparison_at: @since..)
          .includes(:rating, rating_qualities: :quality).order(id: :desc).to_a
        return [] if recent.empty?

        previous = previous_scores_by_rating_film(recent.map { |set| set.rating.rating_film_id })
        recent.map do |set|
          changes = RatingQualityChanges.between(previous.fetch(set.rating.rating_film_id, []), set.rating_qualities)
          { rating_id: set.rating_id, score_set_id: set.id, changes: }
        end
      end

      def previous_scores_by_rating_film(rating_film_ids)
        previous = RatingQualitySet.joins(:rating)
          .where(ratings: { rating_film_id: rating_film_ids }, comparison_at: ...@since)
          .select("DISTINCT ON (ratings.rating_film_id) rating_quality_sets.id")
          .order("ratings.rating_film_id, ratings.id DESC, rating_quality_sets.id DESC")
        RatingQuality.where(rating_quality_set_id: previous).includes(:rating, :quality)
          .group_by { |score| score.rating.rating_film_id }
      end
    end
  end
end
