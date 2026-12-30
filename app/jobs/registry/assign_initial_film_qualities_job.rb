module Registry
  class AssignInitialFilmQualitiesJob < ApplicationJob
    def perform(film_id:)
      result = QualityManagement::AssignInitialFilmQualities.call(film_id:)
      if result.fetch(:film_quality_set).nil?
        ActivityMonitoring.no_qualities
        Rails.logger.warn({ film_id:, reason: :no_qualities,
          message: I18n.t("registry.assignment.warnings.no_qualities", film_id:) }.to_json)
      end
    rescue Errors::AssignmentFailed => error
      case error.reason
      when :stale_inputs then ActivityMonitoring.superseded
      when :already_assigned then ActivityMonitoring.record_outcome(ActivityMonitoring::BusinessOutcomes::ALREADY_ASSIGNED)
      when :film_missing then ActivityMonitoring.removed
      else raise
      end
    end
  end
end
