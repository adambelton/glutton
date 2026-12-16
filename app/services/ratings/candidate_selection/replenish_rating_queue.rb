module Ratings
  module CandidateSelection
    class ReplenishRatingQueue
      def self.call(user_id:, limit: 1, excluding_film_id: nil)
        unless limit.is_a?(Integer) && (1..100).cover?(limit)
          raise ArgumentError, "limit must be an integer from 1 to 100"
        end

        RatingFilm.transaction(requires_new: true) do
          user = Identity::User.lock.find_by(id: user_id)
          raise Identity::Errors::Unavailable unless user&.active?

          excluding_film_ids = [ excluding_film_id.presence ].compact
          pending, film_ids = SelectCandidates.call(user:, limit:, excluding_film_ids:) do |shortfall|
            FindCatalogueCandidates.film_ids(user:, excluding_film_ids:, limit: shortfall)
          end
          admitted = AdmitCandidates.call(user:, film_ids:)
          ActivityMonitoring.current_operation_span&.set_operation(ActivityMonitoring::Operations::CREATE_RATING_FILM) if admitted.present?
          pending + admitted
        end
      end
    end
  end
end
