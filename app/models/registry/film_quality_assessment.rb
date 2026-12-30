module Registry
  class FilmQualityAssessment < ApplicationRecord
    belongs_to :film
    belongs_to :film_quality_judgment, optional: true
    has_many :film_quality_sets, dependent: :restrict_with_exception
    has_many :film_qualities, dependent: :restrict_with_exception
    attr_readonly :film_id, :input, :output

    validate :assessment_output

    def support
      film_quality_judgment.present? ? film_quality_judgment.support : output.fetch("support")
    end

    def readonly?
      super || persisted?
    end

    def selected_quality_ids_for(film:)
      unless film_id == film.id && output.fetch("status") == "completed"
        raise Errors::AssignmentFailed.new(reason: :invalid_response)
      end

      unless output.fetch("source") == film.quality_source
        raise Errors::AssignmentFailed.new(reason: :stale_inputs)
      end

      output.fetch("selected_quality_ids")
    end

    def supports_association?(film_id:, quality_id:)
      output.fetch("status") == "completed" && self.film_id == film_id && output.fetch("selected_quality_ids").include?(quality_id)
    end

    private

    def assessment_output
      errors.add(:output, :invalid) unless valid_output?
    end

    def valid_output?
      return false unless output.is_a?(Hash)
      return valid_selection? if film_quality_judgment_id.present?

      return false unless selection_policy_version.nil? && %w[assessed_at source definitions categories question_policy
        minimum_support model support evidence selected_quality_ids
        input_tokens calculated_cost_usd calls call_count selection_decisions status usage_complete].all? { |key| output.key?(key) }
      return false unless %w[completed failed].include?(output["status"])
      return false unless output["source"].is_a?(Hash) && output["source"]["wikipedia_context"].is_a?(Hash)
      return false unless %w[definitions categories calls selection_decisions].all? { |key| snapshot_records?(output[key]) }
      return false unless valid_support?(output["support"]) && valid_paragraph_references?(output["evidence"])

      quality_ids = output["selected_quality_ids"]
      quality_ids.is_a?(Array) && quality_ids.all? { |id| id.is_a?(Integer) && id.positive? } &&
        quality_ids.uniq.size == quality_ids.size
    end

    def valid_selection?
      judgment = film_quality_judgment
      return false unless selection_policy_version.present? && input == [] && judgment.present? && judgment.film_id == film_id
      return false unless output["status"] == "completed" && output["assessed_at"].present? && output["source"].is_a?(Hash) &&
        output["source"]["wikipedia_context"].is_a?(Hash) && output["evidence"] == {} &&
        %w[definitions categories selection_decisions].all? { |key| snapshot_records?(output[key]) }
      decisions = output.fetch("selection_decisions")
      decisions.pluck("quality_id").tally == output.fetch("definitions").pluck("id").tally &&
        output["selected_quality_ids"] == decisions.select { |decision| decision["selected"] }.pluck("quality_id")
    end

    def valid_support?(support)
      support.is_a?(Hash) && support.values.all? { |value| value.is_a?(Numeric) && value.between?(0, 1) }
    end

    def valid_paragraph_references?(evidence)
      evidence.is_a?(Hash) && evidence.values.all? do |references|
        references.is_a?(Array) && references.all? { |id| id.is_a?(String) && id.present? }
      end
    end

    def snapshot_records?(records)
      records.is_a?(Array) && records.all? { |record| record.is_a?(Hash) }
    end
  end
end
