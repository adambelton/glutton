module Ratings
  module QualityScoring
    class ScoreRatingQualities
      class ObtainProfileJudgments
        include EvidenceJudgmentRequests

        def initialize(rating:, revision:)
          @rating, @revision = rating, revision
          @policy = ProfileEvidenceJudge.question_policy
          @model = ProfileEvidenceJudge.model.fetch(:model)
        end

        def call(qualities:, context:, operation_id:)
          groups = qualities.keys.index_with { |id| questions_for(qualities.slice(id)) }
          resolved = compatible_groups(qualities, groups)
          missing = qualities.except(*resolved.keys)
          return resolved if missing.empty?

          questions = questions_for(missing)
          state = { taste_profile: @revision.profile, qualities: missing }
          result = infer(state:, questions:, operation_id:) do |native|
            ProfileEvidenceJudge.judge(state, questions: native, context:)
          end
          @rating.rating_film.with_lock do
            winners = Rating.uncached { compatible_groups(qualities, groups) }
            next winners if winners.size == qualities.size

            input = { "reaction" => @rating.reaction, "qualities" => missing, "questions" => questions }
            batch = @rating.rating_quality_judgments.create!(rating_film: @rating.rating_film,
              taste_profile_revision: @revision, kind: RatingQualityJudgment::Kinds::PROFILE, input:, **result)
            missing.keys.index_with(batch).merge(winners)
          end
        end

        private

        def compatible_groups(qualities, groups)
          resolved = {}
          RatingQualityJudgment.where(kind: RatingQualityJudgment::Kinds::PROFILE, rating_film_id: @rating.rating_film_id,
            taste_profile_revision: @revision, model: @model, inference_policy_version: @policy.fetch("version")).order(:id).each do |batch|
            next unless batch.input.fetch("reaction") == @rating.reaction

            groups.each do |id, questions|
              next if resolved.key?(id) || batch.input.fetch("qualities")[id] != qualities.fetch(id)
              ids = batch.question_ids(id).values
              next unless batch.input.fetch("questions").slice(*ids) == questions

              resolved[id] = batch
            end
            break if resolved.size == qualities.size
          end
          resolved.values.uniq.each(&:verify_answers!)
          resolved
        end
      end
    end
  end
end
