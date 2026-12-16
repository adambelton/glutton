module Ratings
  class TasteProfileSynthesis < ApplicationRecord
    self.table_name = "taste_profile_revision_evals"

    belongs_to :taste_profile
    attr_readonly :taste_profile_id, :input, :output

    validate :synthesis_output

    def self.record!(taste_profile:, generation:)
      create!(taste_profile:, input: generation.input, output: generation.result)
    end

    def readonly?
      super || persisted?
    end

    def revision_attributes
      {
        profile: output.fetch("profile"),
        annotations: output.fetch("annotations", []),
        notes: output.fetch("evidence").map { |notes| notes.slice("film_id", "text") }
      }
    end

    private

    def synthesis_output
      errors.add(:output, :invalid) unless valid_output?
    end

    def valid_output?
      return false unless output.is_a?(Hash) && %w[evidence profile synthesis trace_id].all? { |key| output.key?(key) }

      evidence, profile, synthesis = output.values_at("evidence", "profile", "synthesis")
      return false unless evidence.is_a?(Array) && evidence.all? { |notes| valid_note?(notes) }
      if output.key?("summary")
        summary = output.fetch("summary")
        return false unless summary.is_a?(String) && summary.present? == profile.present?
      end

      if evidence.empty?
        profile == "" && synthesis.nil?
      elsif profile == "" && summary == "" && output["annotations"] == []
        valid_synthesis?(synthesis) || (synthesis.nil? && evidence.pluck("film_id").uniq.size < TasteProfile::MINIMUM_SUPPORTING_FILMS)
      else
        profile.is_a?(String) && profile.present? && valid_synthesis?(synthesis)
      end
    end

    def valid_note?(notes)
      notes.is_a?(Hash) &&
        notes.values_at("rating_id", "film_id").all? { |id| id.is_a?(Integer) && id.positive? } &&
        notes["film_title"].is_a?(String) && notes["text"].is_a?(String) && notes["text"].present? &&
        notes.key?("film_release_date")
    end

    def valid_synthesis?(synthesis)
      return false unless synthesis.is_a?(Hash)

      provider, model, usage = synthesis.values_at("provider", "model", "usage")
      [ provider, model ].all? { |text| text.is_a?(String) && text.present? } &&
        usage.is_a?(Hash) && usage.values_at("input", "output").all? { |count| count.is_a?(Integer) && count >= 0 }
    end
  end
end
