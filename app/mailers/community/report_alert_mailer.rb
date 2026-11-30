module Community
  class ReportAlertMailer < ApplicationMailer
    def notification(recipient:, report_id:, escalated:)
      @copy = escalated ? "community.report_alerts.escalated" : "community.report_alerts.submitted"
      @link = Identity::MailOrigin.call + Rails.application.routes.url_helpers.community_moderation_report_path(report_id)
      mail(to: recipient, subject: I18n.t("#{@copy}.subject"))
    end
  end
end
