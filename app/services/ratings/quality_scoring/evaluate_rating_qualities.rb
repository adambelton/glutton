module Ratings
  module QualityScoring
    class EvaluateRatingQualities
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
        @input = previous_assessment&.input&.dup || []
        @responses = @previous_result&.fetch("provider_responses")&.dup || []
      end

      def call(client:)
        @result = if @journal_evidence.present?
          @journal_evidence.merge("trace_id" => @trace_id)
        else
          journal_check = CheckJournalEvidence.new(notes: @notes, qualities: @qualities, rating_value: @rating_value, trace_id: @trace_id).call(client:)
          capture_calls(journal_check)
          journal_check.result
        end
        @result = @result.merge("provider_responses" => @responses)
        return self if @profile_revision_id.nil?

        unresolved_qualities = qualities_without_journal_judgments(@result)
        profile_result = if @previous_result.present? && unresolved_qualities == qualities_without_journal_judgments(@previous_result)
          @previous_result.fetch("implicit_assessment")
        else
          profile_check = CheckProfileEvidence.new(profile_revision_id: @profile_revision_id, profile: @profile, qualities: unresolved_qualities,
            rating_value: @rating_value, previous_evidence: @profile_evidence).call(client:)
          capture_calls(profile_check)
          profile_check.result
        end
        @result = @result.merge("implicit_assessment" => profile_result)
        self
      end

      private

      def capture_calls(evidence_check)
        evidence_check.provider_calls.each do |call|
          @input << call.slice("phase", "request")
          @responses << call.slice("phase", "response")
        end
      end

      def qualities_without_journal_judgments(result)
        resolved_ids = result.fetch("decisions").select { |decision| decision.fetch("determination").present? }.pluck("quality_id")
        result.fetch("qualities").except(*resolved_ids.map(&:to_s))
      end
    end
  end
end
