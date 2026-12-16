module Recommendations
  module CandidateSelection
    class CalculateRecommendationMatch
      Candidate = Data.define(:film_id, :score, :contributions) do
        def percentage
          ((score + 3) * Rational(100, 6)).clamp(0, 100)
        end

        def match_percentage
          percentage.round
        end
      end

      def self.for_user(user_id:, quality_ids: nil)
        scores = ::Ratings::RatingQuality.current_rating_qualities_for_user(user_id:)
        scores = scores.where(quality_id: quality_ids) if quality_ids
        new(rating_scores: scores.joins(rating: :rating_film).pluck("rating_films.film_id", :quality_id, :score))
      end

      def initialize(rating_scores:)
        @scores_by_film = {}
        @totals = Hash.new(0)
        @counts = Hash.new(0)
        rating_scores.each do |film_id, quality_id, score|
          (@scores_by_film[film_id] ||= {})[quality_id] = score
          @totals[quality_id] += score
          @counts[quality_id] += 1
        end
        @averages = @counts.to_h { |quality_id, count| [ quality_id, Rational(@totals.fetch(quality_id), count) ] }
      end

      def assessed_film_count
        @scores_by_film.size
      end

      def candidate(film_id:, quality_ids:)
        own_scores = @scores_by_film.fetch(film_id, {})
        contributions = quality_ids.uniq.to_h do |quality_id|
          [ quality_id, average_without_candidate(quality_id, own_scores) ]
        end
        score = contributions.empty? ? 0 : Rational(contributions.values.sum, contributions.size)
        Candidate.new(film_id:, score:, contributions:)
      end

      private

      def average_without_candidate(quality_id, own_scores)
        return @averages.fetch(quality_id, 0) unless own_scores.key?(quality_id)

        count = @counts.fetch(quality_id) - 1
        return 0 if count.zero?

        Rational(@totals.fetch(quality_id) - own_scores.fetch(quality_id), count)
      end
    end
  end
end
