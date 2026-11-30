module Community
  module Reporting
    class EscalateReport
      def self.call(actor_id:, report_id:)
        Report.transaction do
          moderator = Identity::UserRegistered.lock.find_by(id: actor_id)
          raise Errors::ModerationAccessDenied unless moderator.present?

          report = Report.lock.find_by(id: report_id)
          unless report.present?
            Report.require_review_access!(moderator:)
            raise ActiveRecord::RecordNotFound
          end

          report.escalate!(moderator:)
          DeliverReportAlertJob.enqueue!(report_id: report.id)
          report
        end
      end
    end
  end
end
