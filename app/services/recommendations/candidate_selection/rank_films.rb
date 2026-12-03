module Recommendations
  module CandidateSelection
    class RankFilms
      Candidate = Data.define(:film_id, :score, :contributions)

      def self.call(film_ids:, quality_ids_by_film:, scores_by_quality:, limit:)
        ActivityMonitoring.current_operation_span&.set_operation(ActivityMonitoring::Operations::RANK_RECOMMENDATION_FILMS)
        film_ids.min_by(limit) do |film_id|
          score = quality_ids_by_film.fetch(film_id, []).sum { |quality_id| scores_by_quality.fetch(quality_id) }
          [ -score, film_id ]
        end
      end

      def self.candidate(film_id:, quality_ids:, scores_by_quality:)
        contributions = quality_ids.to_h { |quality_id| [ quality_id, scores_by_quality.fetch(quality_id, 0) ] }
        Candidate.new(film_id:, score: contributions.values.sum, contributions:)
      end
    end
  end
end
