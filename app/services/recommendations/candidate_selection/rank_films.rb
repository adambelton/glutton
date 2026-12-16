module Recommendations
  module CandidateSelection
    class RankFilms
      def self.call(film_ids:, quality_ids_by_film:, match_calculation:, limit:)
        ActivityMonitoring.current_operation_span&.set_operation(ActivityMonitoring::Operations::RANK_RECOMMENDATION_FILMS)
        candidates = film_ids.lazy.map do |film_id|
          match_calculation.candidate(film_id:, quality_ids: quality_ids_by_film.fetch(film_id, []))
        end
        candidates.min_by(limit) { |candidate| [ -candidate.percentage, candidate.film_id ] }
      end
    end
  end
end
