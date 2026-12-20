module Ratings
  module QualityScoring
    class AssessRatingQualities
      attr_reader :input, :result

      def initialize(notes:, qualities:, rating_value:, profile_revision_id:, profile:, trace_id:, journal_evidence: nil,
        profile_evidence: nil, previous_assessment: nil)
        @qualities = qualities
        @rating_value = rating_value
        @profile_revision_id = profile_revision_id
        @profile = profile
        @notes = notes
        @trace_id = trace_id
        @journal_evidence = journal_evidence
        @profile_evidence = profile_evidence
        @previous_result = previous_assessment&.result
      end

      def call(judgment_session:)
        @result = if @journal_evidence.present?
          @journal_evidence.merge("trace_id" => @trace_id, "usage" => nil)
        else
          CheckJournalEvidence.new(notes: @notes, qualities: @qualities, rating_value: @rating_value, trace_id: @trace_id)
            .call(judgment_session:).result
        end
        if @profile_revision_id.present?
          unresolved_qualities = qualities_without_journal_judgments(@result)
          profile_result = if @previous_result.present? && unresolved_qualities == qualities_without_journal_judgments(@previous_result)
            @previous_result.fetch("implicit_assessment")
          else
            CheckProfileEvidence.new(profile_revision_id: @profile_revision_id, profile: @profile, qualities: unresolved_qualities,
              rating_value: @rating_value, previous_evidence: @profile_evidence).call(judgment_session:).result
          end
          @result = @result.merge("implicit_assessment" => profile_result)
        end
        @input = judgment_session.requests.dup
        @result = @result.merge("provider_responses" => judgment_session.responses.dup, "business_operation_id" => judgment_session.business_operation_id)
        self
      end

      private

      def qualities_without_journal_judgments(result)
        resolved_ids = result.fetch("decisions").select { |decision| decision.fetch("determination").present? }.pluck("quality_id")
        result.fetch("qualities").except(*resolved_ids.map(&:to_s))
      end
    end
  end
end
