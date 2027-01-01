module Ratings
  module QualityScoring
    class RatingQualityChanges
      ChangeSet = Data.define(:has_score_set, :changes)

      def self.for_rating(user_id:, rating_id:)
        for_ratings(user_id:, rating_ids: [ rating_id ])[rating_id]&.changes
      end

      def self.for_ratings(user_id:, rating_ids:)
        return {} if rating_ids.empty?

        snapshots = score_snapshots(user_id:, rating_ids:)
        set_ids = snapshots.flat_map { |_, initial, previous| [ initial, previous ] }.compact.uniq
        scores = RatingQuality.where(rating_quality_set_id: set_ids).includes(:quality).group_by(&:rating_quality_set_id)

        snapshots.to_h do |rating_id, initial, previous|
          changes = initial.present? ? between(scores.fetch(previous, []), scores.fetch(initial, [])) : []
          [ rating_id, ChangeSet.new(has_score_set: initial.present?, changes:) ]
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

      def self.score_snapshots(user_id:, rating_ids:)
        Rating.joins(:rating_film).where(id: rating_ids, rating_films: { user_id: })
          .joins(<<~SQL)
            LEFT JOIN LATERAL (
              SELECT MIN(id) AS set_id
              FROM rating_quality_sets
              WHERE rating_id = ratings.id
            ) AS initial ON TRUE
            LEFT JOIN LATERAL (
              SELECT earlier_scores.id AS set_id
              FROM ratings AS earlier
              JOIN rating_quality_sets AS earlier_scores ON earlier_scores.rating_id = earlier.id
              WHERE earlier.rating_film_id = ratings.rating_film_id
                AND earlier.id < ratings.id
                AND earlier_scores.comparison_at <= ratings.created_at
              ORDER BY earlier.id DESC, earlier_scores.id DESC
              LIMIT 1
            ) AS previous ON initial.set_id IS NOT NULL
          SQL
          .pluck("ratings.id", "initial.set_id", "previous.set_id")
      end
      private_class_method :score_snapshots
    end
  end
end
