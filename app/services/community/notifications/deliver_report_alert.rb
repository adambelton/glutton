require "net/smtp"

module Community
  module Notifications
    class DeliverReportAlert
      SAFETY_INBOX = "hello@glutton.watch".freeze

      def self.to_moderator(report_id:, recipient_id:)
        notification, address = notification_for(report_id:, recipient_id:)
        return if notification.nil? || notification.email_sent_at.present?

        deliver(recipient: address, report_id:, escalated: false)
        notification.record_email_delivery!
      rescue ActiveRecord::RecordNotFound
        # The recipient or report was removed while the job was running.
      end

      def self.to_safety_inbox(report_id:)
        report = Report.find_by(id: report_id)
        return if report.nil? || report.escalation_email_sent_at.present?

        deliver(recipient: SAFETY_INBOX, report_id:, escalated: true)
        report.record_escalation_email_delivery!
      end

      def self.notification_for(report_id:, recipient_id:)
        Notification.transaction do
          recipient = Identity::UserRegistered.lock.find_by(id: recipient_id)
          next unless recipient.present? && Moderation::Access.review?(user: recipient)

          report = Report.lock("FOR KEY SHARE").find_by(id: report_id)
          next unless report.present?

          [ Notification.record!(recipient:, source: report), recipient.email_address ]
        end
      end

      def self.deliver(recipient:, report_id:, escalated:)
        raise Errors::ReportAlertDeliveryUnavailable if Rails.env.production? && ReportAlertMailer.delivery_method == :test

        ReportAlertMailer.notification(recipient:, report_id:, escalated:).deliver_now
      rescue Net::SMTPError, Timeout::Error, IOError, SocketError, SystemCallError, OpenSSL::SSL::SSLError
        raise Errors::ReportAlertDeliveryUnavailable, cause: nil
      end

      private_class_method :notification_for, :deliver
    end
  end
end
