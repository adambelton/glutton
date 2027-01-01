module Ratings
  module QualityScoring
    class ScoreRatingQualities
      class AssessRatingQualities
        VERSION = "1".freeze

        def initialize(rating:, film_quality_set:, definitions:, revision:, obtain_journal_judgment:, obtain_profile_judgments:)
          @rating, @film_quality_set, @definitions = rating, film_quality_set, definitions
          @revision, @obtain_journal_judgment, @obtain_profile_judgments = revision, obtain_journal_judgment, obtain_profile_judgments
          @version = VERSION
        end

        def call(context:, operation_id:)
          journal = @obtain_journal_judgment.call(qualities: @definitions, context:, operation_id:) if @rating.notes.present?
          basis = { rating: @rating, film_quality_set: @film_quality_set, journal_judgment: journal,
            composition_policy_version: @version, definitions: @definitions }

          # Journal precedence depends only on this basis. A scoring-only replay
          # can resolve the required Profile groups without repeating interpretation.
          prior = compatible(basis)
          journal_decisions = if prior.present?
            prior.decisions.fetch(RatingQualityJudgment::Kinds::JOURNAL)
          else
            @definitions.keys.index_with { |id| InterpretQualityEvidence.call(journal.answers_for(id)) if journal.present? }
          end
          unresolved = @definitions.select { |id, _| journal_decisions.fetch(id).nil? }
          revision = @revision if unresolved.present?
          groups = if revision&.profile.present?
            @obtain_profile_judgments.call(qualities: unresolved, context:, operation_id:)
          else
            {}
          end
          origins = groups.flat_map { |id, batch| batch.question_ids(id).values.map { |key| [ key, batch.id ] } }.to_h
          dependencies = basis.merge(taste_profile_revision: revision, profile_origins: origins)
          existing = compatible(dependencies)
          return existing if existing.present?

          profile_decisions = groups.to_h { |id, batch| [ id, InterpretQualityEvidence.call(batch.answers_for(id)) ] }
          @rating.rating_film.with_lock do
            Rating.uncached { compatible(dependencies) } || RatingQualityAssessment.create!(**dependencies,
              decisions: { RatingQualityJudgment::Kinds::JOURNAL => journal_decisions,
                RatingQualityJudgment::Kinds::PROFILE => profile_decisions })
          end
        end

        private

        def compatible(dependencies)
          RatingQualityAssessment.where(dependencies).order(:id).first
        end
      end
    end
  end
end
