module Ratings
  module CandidateSelection
    class PreviewCandidates
      def self.film_ids(user:, limit:, excluding_film_ids:)
        pending, film_ids = SelectCandidates.call(user:, limit:, excluding_film_ids:) do |shortfall|
          FindCatalogueCandidates.film_ids(user:, excluding_film_ids:, limit: shortfall)
        end
        pending.map(&:film_id) + film_ids
      end
    end
  end
end
