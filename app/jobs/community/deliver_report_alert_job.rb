module Community
  class DeliverReportAlertJob < ApplicationJob
    self.enqueue_after_transaction_commit = false

    retry_on ActiveRecord::Deadlocked, Errors::ReportAlertDeliveryUnavailable, wait: :polynomially_longer, attempts: 5

    before_enqueue :discard_retired_delivery
    before_perform :discard_retired_delivery

    def self.enqueue!(report_id:, recipient_id: nil)
      perform_later(report_id:, recipient_id:) do |job|
        raise job.enqueue_error if job.enqueue_error.present?
      end
    end

    def perform(report_id:, recipient_id:)
      if recipient_id.present?
        Notifications::DeliverReportAlert.to_moderator(report_id:, recipient_id:)
      else
        Notifications::DeliverReportAlert.to_safety_inbox(report_id:)
      end
    end
    private

    def discard_retired_delivery
      throw :abort
    end
  end
end
