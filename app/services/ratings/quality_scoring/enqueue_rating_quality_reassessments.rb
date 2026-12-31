module Ratings
  module QualityScoring
    class EnqueueRatingQualityReassessments
      BATCH_SIZE = 50

      def self.enqueue!(scope:)
        films = Registry::FilmQuality.current.joins(:film_quality_set).select("film_quality_sets.film_id")
        applicable = Rating.current.joins(:rating_film).where(rating_films: { film_id: films })
        candidates = case scope
        when "journal" then applicable.with_notes
        when "profile"
          profiles = TasteProfileRevision.where(id: TasteProfileRevision.group(:taste_profile_id).select("MAX(id)"))
            .where.not(profile: "").select(:taste_profile_id)
          applicable.where(rating_films: { user_id: TasteProfile.where(id: profiles).select(:user_id) })
        when "composition", "scoring" then Rating.current.where.not(current_rating_quality_set_id: nil)
        else raise ArgumentError, "Choose a Ratings reconciliation scope"
        end
        counts = { eligible: 0, enqueued: 0 }

        candidates.find_each(batch_size: BATCH_SIZE) do |rating|
          RatingFilm.transaction(requires_new: true) do
            rating_film = RatingFilm.lock.find_by(id: rating.rating_film_id)
            next unless rating_film&.user&.active?
            next unless candidates.exists?(rating.id)

            counts[:eligible] += 1
            next if AssessmentJobs.unfinished_for?(rating.id)

            AssessRatingQualitiesJob.enqueue!(rating.id)
            counts[:enqueued] += 1
          end
        end
        counts
      end
    end
  end
end
