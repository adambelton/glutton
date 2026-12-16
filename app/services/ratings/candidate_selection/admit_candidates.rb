module Ratings
  module CandidateSelection
    class AdmitCandidates
      # The caller must hold the active account's row lock through this operation.
      def self.call(user:, film_ids:)
        film_ids.map { |film_id| RatingFilm.create!(user:, film_id:) }
      end
    end
  end
end
