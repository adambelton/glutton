module Ratings
  module QualityScoring
    class ScoreRatingQualities
      class AcceptRatingQualityScores
        def self.call(rating:, assessment:, expected_head:, scoring_version:)
          Rating.transaction(requires_new: true) do
            owner = Identity::User.lock.find(rating.rating_film.user_id)
            lineage = RatingFilm.lock.find_by!(id: rating.rating_film_id, user: owner)
            unless owner.active? && lineage.ratings.maximum(:id) == rating.id
              raise Errors::QualityAssessmentFailed.new(reason: :stale_rating)
            end

            current_rating = lineage.ratings.lock.find(rating.id)
            candidate = current_rating.rating_quality_assessments.find_by(id: assessment.id)
            raise Errors::QualityApplicationUnavailable unless candidate.present?

            lineage.film.lock!("FOR SHARE")
            Registry::Quality.connection.execute("LOCK TABLE qualities IN SHARE MODE")
            unless candidate.film_quality_set_id == lineage.film.current_film_quality_set_id &&
                candidate.definitions == lineage.accepted_quality_definitions && current_policies?(candidate, scoring_version)
              raise Errors::QualityAssessmentFailed.new(reason: :stale_inputs)
            end
            if candidate.unresolved_ids.present?
              latest = TasteProfile.find_by(user: owner)&.current_revision
              next if latest&.id != candidate.taste_profile_revision_id
            end

            current = current_rating.current_rating_quality_set
            if current.present? && current.rating_quality_assessment_id == candidate.id && current.scoring_policy_version == scoring_version
              current.verify_membership!
              current
            elsif current_rating.current_rating_quality_set_id == expected_head
              current_rating.apply_quality_assessment!(assessment: candidate, expected_head:, scoring_version:)
            end
          end
        end

        def self.current_policies?(assessment, scoring_version)
          journal = assessment.journal_judgment
          scoring_version == RatingQualityScores::VERSION && assessment.composition_policy_version == AssessRatingQualities::VERSION &&
            (journal.nil? || (journal.inference_policy_version == JournalEvidenceJudge::VERSION && journal.model == JournalEvidenceJudge.model.fetch(:model))) &&
            assessment.profile_judgments.all? do |batch|
              batch.inference_policy_version == ProfileEvidenceJudge::VERSION && batch.model == ProfileEvidenceJudge.model.fetch(:model)
            end
        end
        private_class_method :current_policies?
      end
    end
  end
end
