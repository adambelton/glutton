require "test_helper"

module Community
  class NotificationStorageTest < ActiveSupport::TestCase
    test "deleting a report in the database removes its notifications and prevents dangling sources" do
      password = "a long test password"
      recipient = Identity::UserRegistered.create!(email_address: "notification-storage@example.test", password:,
        password_confirmation: password, email_confirmed_at: Time.current)
      curation = PostCommunityCuration.create!(title: "A curation", description: "Curation text.",
        community_user: recipient.create_community_user!)
      report = Report.capture(reportable: curation, reporter: recipient, evidence: { "title" => curation.title },
        reason: "other", explanation: "A report for the storage contract")
      assert report.persisted?
      notification = Notification.record!(recipient:, source: report)

      Report.where(id: report.id).delete_all
      refute Notification.exists?(notification.id)

      assert_raises ActiveRecord::InvalidForeignKey do
        Notification.transaction(requires_new: true) do
          Notification.insert_all!([ { recipient_id: recipient.id, source_type: Report.polymorphic_name, source_id: report.id } ])
        end
      end

      assert_raises ActiveRecord::InvalidForeignKey do
        Notification.transaction(requires_new: true) do
          Notification.insert_all!([ { recipient_id: recipient.id, source_type: Post.polymorphic_name, source_id: curation.id } ])
        end
      end
    end
  end
end
