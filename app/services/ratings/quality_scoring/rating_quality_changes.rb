module Ratings
  module QualityScoring
    class RatingQualityChanges
      ChangeSet = Data.define(:assessed, :changes)

      def self.for_rating(user_id:, rating_id:)
        for_ratings(user_id:, rating_ids: [ rating_id ])[rating_id]&.changes
      end

      def self.for_ratings(user_id:, rating_ids:)
        return {} if rating_ids.empty?

        snapshots = evaluation_snapshots(user_id:, rating_ids:)
        evaluation_ids = snapshots.flat_map { |_, initial, previous| [ initial, previous ] }.compact.uniq
        scores = RatingQuality.where(rating_quality_eval_id: evaluation_ids).includes(:quality).group_by(&:rating_quality_eval_id)

        snapshots.to_h do |rating_id, initial, previous|
          changes = initial.present? ? between(scores.fetch(previous, []), scores.fetch(initial, [])) : []
          [ rating_id, ChangeSet.new(assessed: initial.present?, changes:) ]
        end
      end

      def self.between(previous, current)
        before = previous.index_by(&:quality_id)
        after = current.index_by(&:quality_id)
        (after.keys | before.keys).filter_map do |quality_id|
          earlier, latest = before[quality_id], after[quality_id]
          delta = (latest&.score || 0) - (earlier&.score || 0)
          next if delta.zero?

          evidence = latest || earlier
          { quality_id:, name: evidence.quality.name, delta:, source: evidence.score_source }
        end.sort_by do |change|
          [ RatingQuality::ScoreSources::ALL.index(change.fetch(:source)), -change.fetch(:delta).abs, change.fetch(:name) ]
        end
      end

      def self.evaluation_snapshots(user_id:, rating_ids:)
        Rating.joins(:rating_film).where(id: rating_ids, rating_films: { user_id: })
          .joins(<<~SQL)
            LEFT JOIN LATERAL (
              SELECT MIN(rating_quality_eval_id) AS evaluation_id
              FROM rating_qualities
              WHERE rating_id = ratings.id
            ) AS initial ON TRUE
            LEFT JOIN LATERAL (
              SELECT earlier_scores.rating_quality_eval_id AS evaluation_id
              FROM ratings AS earlier
              JOIN rating_qualities AS earlier_scores ON earlier_scores.rating_id = earlier.id
              JOIN rating_quality_evals AS assessment ON assessment.id = earlier_scores.rating_quality_eval_id
              WHERE earlier.rating_film_id = ratings.rating_film_id
                AND earlier.id < ratings.id
                AND assessment.created_at <= ratings.created_at
              ORDER BY earlier.id DESC, earlier_scores.rating_quality_eval_id DESC
              LIMIT 1
            ) AS previous ON initial.evaluation_id IS NOT NULL
          SQL
          .pluck("ratings.id", "initial.evaluation_id", "previous.evaluation_id")
      end
      private_class_method :evaluation_snapshots
    end
  end
end
