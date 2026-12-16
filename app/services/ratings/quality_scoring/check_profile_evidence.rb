module Ratings
  module QualityScoring
    class CheckProfileEvidence
      VERSIONS = %w[1].freeze
      CURRENT_VERSION = VERSIONS.last

      attr_reader :provider_calls, :result

      def self.question_policy
        JSON.parse(File.read(File.join(__dir__, "check_profile_evidence_v#{CURRENT_VERSION}.json"))).merge("version" => CURRENT_VERSION)
      end

      def initialize(profile_revision_id:, profile:, qualities:, rating_value:, previous_evidence: nil)
        @profile_revision_id, @profile, @qualities, @rating_value = profile_revision_id, profile, qualities, rating_value
        @contract = self.class.question_policy
        @previous_evidence = previous_evidence
      end

      def call(client:)
        inherited_calls, source_ids = reusable_evidence(client)
        qualities_to_assess = @qualities.except(*source_ids.keys)
        questions = build_questions(qualities_to_assess)
        @provider_calls = []
        response = answer(client, questions, qualities_to_assess) if questions.present?
        exchanges = questions.map { |id, question| { "id" => id, "question" => question, "result" => response.fetch("answers").fetch(id) } }
        calls = inherited_calls + [ exchanges ].reject(&:empty?)
        answers = calls.flatten(1).to_h { |exchange| exchange.values_at("id", "result") }

        @result = {
          "profile_revision_id" => @profile_revision_id, "profile" => @profile,
          "calls" => calls, "question_policy" => @contract,
          "determinations" => determinations(answers),
          "configuration" => (client.configuration if response.present?),
          "model" => response&.fetch("model") || (@previous_evidence.fetch("model") if source_ids.present?),
          "usage" => response&.fetch("usage")
        }
        @result["source_evaluation_ids"] = source_ids if source_ids.present?
        self
      end

      private

      def reusable_evidence(client)
        previous = @previous_evidence
        return [ [], {} ] unless previous.present? && previous.fetch("profile_revision_id") == @profile_revision_id &&
          previous.fetch("profile") == @profile && previous["question_policy"]&.except("version") == @contract.except("version") &&
          previous["model"] == client.configuration.fetch("model")

        calls = previous.fetch("calls")
        answered_ids = calls.flatten(1).pluck("id").to_set
        previous_qualities = previous.fetch("qualities")
        previous_sources = previous.fetch("source_evaluation_ids", {})
        reused_ids = Set.new
        sources = @qualities.each_with_object({}) do |(quality_id, definition), source_ids|
          next unless previous_qualities[quality_id] == definition

          question_ids = @contract.fetch("questions").keys.map { |judgment| question_id(quality_id, judgment) }
          next unless question_ids.all? { |id| answered_ids.include?(id) }

          reused_ids.merge(question_ids)
          source_ids[quality_id] = previous_sources.fetch(quality_id, previous.fetch("evaluation_id"))
        end
        inherited_calls = calls.map { |call| call.select { |exchange| reused_ids.include?(exchange.fetch("id")) } }.reject(&:empty?)
        [ inherited_calls, sources ]
      end

      def build_questions(qualities)
        return {} if @profile.blank?

        film_reaction = RatingQualityScores.film_reaction(@rating_value)
        qualities.keys.each_with_object({}) do |quality_id, questions|
          @contract.fetch("questions").each do |judgment, question|
            questions[question_id(quality_id, judgment)] = question.merge("instructions" => question.fetch("instructions")
              .gsub("{quality_id}", quality_id).gsub("{film_reaction}", film_reaction))
          end
        end
      end

      def question_id(quality_id, judgment)
        "quality_#{quality_id}_#{judgment}"
      end

      def answer(client, questions, qualities)
        state = { taste_profile: @profile, qualities: }
        phase = "assess-implicit-quality-evidence"
        request = { "model" => client.configuration.fetch("model"), "state" => state, "questions" => questions }
        response = client.answer(state:, questions:, phase:)
        @provider_calls << { "phase" => phase, "request" => request, "response" => response }
        response
      rescue TypeSafeClient::Error => error
        raise Errors::QualityAssessmentFailed.new(reason: error.reason), cause: nil
      end

      def determinations(answers)
        return {} if answers.empty?

        @qualities.keys.filter_map do |quality_id|
          probabilities = @contract.fetch("questions").keys.index_with do |judgment|
            answers.fetch(question_id(quality_id, judgment)).fetch("noul")
          end
          determination = InterpretQualityEvidence.call(probabilities:, policy: @contract, positive: false)
          [ quality_id, determination ] if determination.present?
        end.to_h
      end
    end
  end
end
