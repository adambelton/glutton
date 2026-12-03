module Ratings
  module QualityScoring
    class CountPreferenceEvidence
      SOURCES = %w[direct_notes glutton_profile ratings_only].freeze

      def self.call(user_id:)
        classifications = RatingQuality::Classifications
        source = Arel.sql(<<~SQL.squish, baseline: classifications::UNEXPRESSED, implicit: classifications::IMPLICITLY_EXPRESSED)
          CASE
            WHEN rating_qualities.classification = :baseline THEN 'ratings_only'
            WHEN rating_qualities.classification = :implicit
              AND (rating_quality_evals.output #> '{implicit_assessment,determinations}')
                -> CAST(rating_qualities.quality_id AS text) IS NOT NULL THEN 'glutton_profile'
            ELSE 'direct_notes'
          END
        SQL
        counts = RatingQuality.current_rating_qualities_for_user(user_id:).joins(:rating_quality_eval)
          .group(Arel.sql("1")).pluck(source, Arel.star.count).to_h
        SOURCES.index_with { |name| counts.fetch(name, 0) }
      end
    end
  end
end
