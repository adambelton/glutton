module Community
  class Notification < ApplicationRecord
    self.table_name = "community_notifications"

    belongs_to :recipient, class_name: "Identity::UserRegistered"
    belongs_to :source, polymorphic: true

    scope :unread, -> { where(read_at: nil) }

    def self.record!(recipient:, source:)
      create_or_find_by!(recipient:, source:)
    end

    def self.visible_to(viewer:)
      recipient_notifications = where(recipient: viewer)
      comment_sources = CommentContent.visible_notification_sources(viewer:)
      report_sources = Report.visible_notification_sources(viewer:)
      recipient_notifications.from_sources(comment_sources).or(recipient_notifications.from_sources(report_sources))
    end

    def self.from_sources(sources)
      where(source_type: sources.model.polymorphic_name, source_id: sources.select(:id))
    end

    def self.with_inbox_details
      preload(source: { comment: [ :post, { film_endorsement: :film } ] })
    end

    def open!(viewer:)
      raise ActiveRecord::RecordNotFound unless source.present?

      source.require_notification_access!(viewer:)
      mark_read!
      self
    end

    def inbox_message
      source.notification_message
    end

    def destination_path(routes:)
      source.notification_path(routes:)
    end

    def record_email_delivery!
      with_lock { update!(email_sent_at: Time.current) if email_sent_at.nil? }
    end

    private

    def mark_read!
      with_lock { update!(read_at: Time.current) if read_at.nil? }
    end
  end
end
