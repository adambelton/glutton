module Ratings
  module CandidateSelection
    class SelectCandidates
      def self.call(user:, limit:, excluding_film_ids:)
        pending = RatingFilm.where(user:).pending.where.not(film_id: excluding_film_ids).order(:created_at, :id).limit(limit).to_a
        shortfall = limit - pending.size
        return [ pending, [] ] unless shortfall.positive?

        [ pending, yield(shortfall) ]
      end
    end
  end
end
