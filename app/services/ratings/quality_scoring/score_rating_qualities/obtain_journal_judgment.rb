module Ratings
  module QualityScoring
    class ScoreRatingQualities
      class ObtainJournalJudgment
        include EvidenceJudgmentRequests
        MAXIMUM_QUALITIES = 560

        def initialize(rating:)
          @rating = rating
          @policy = JournalEvidenceJudge.question_policy
          @model = JournalEvidenceJudge.model.fetch(:model)
        end

        def call(qualities:, context:, operation_id:)
          raise Errors::QualityAssessmentFailed.new(reason: :too_large) if qualities.size > MAXIMUM_QUALITIES

          questions = questions_for(qualities, journal_rating_id: @rating.id)
          input = { "reaction" => @rating.reaction, "qualities" => qualities, "questions" => questions }
          existing = compatible(input)
          return existing if existing.present?

          state = { notes: { @rating.id.to_s => @rating.notes }, qualities: }
          result = infer(state:, questions:, operation_id:) do |native|
            JournalEvidenceJudge.judge(state, questions: native, context:)
          end
          @rating.rating_film.with_lock do
            Rating.uncached { compatible(input) } || @rating.rating_quality_judgments.create!(
              rating_film: @rating.rating_film, kind: RatingQualityJudgment::Kinds::JOURNAL, input:, **result)
          end
        end

        private

        def compatible(input)
          judgment = @rating.rating_quality_judgments.where(kind: RatingQualityJudgment::Kinds::JOURNAL, model: @model,
            inference_policy_version: @policy.fetch("version")).order(:id).detect { |batch| batch.input == input }
          judgment&.verify_answers!
          judgment
        end
      end
    end
  end
end
