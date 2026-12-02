ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"

# Exercise retained controllers with routes that are absent from the live route set.
module RetainedCommunityRoutes
  class << self
    attr_accessor :enabled
  end
end

RetainedCommunityRoutes.enabled = true
Rails.application.routes.append do
  constraints ->(_request) { RetainedCommunityRoutes.enabled } do
    draw :retained_community
  end
end
Rails.application.reload_routes!

module RetainedCommunityAlerts
  extend ActiveSupport::Concern

  included do
    setup { set_retired_alert_callbacks(false) }
    teardown { set_retired_alert_callbacks(true) }
  end

  private

  def set_retired_alert_callbacks(enabled)
    [ Community::DeliverCommentNotificationJob, Community::DeliverReportAlertJob ].each do |job|
      %i[enqueue perform].each do |event|
        if enabled
          job.set_callback(event, :before, :discard_retired_delivery)
        else
          job.skip_callback(event, :before, :discard_retired_delivery)
        end
      end
    end
  end
end

module ActiveSupport
  class TestCase
    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    def create_community_account(**attributes)
      profile = attributes.extract!(:community_username, :community_avatar_preset)
      Identity::UserRegistered.create!(**attributes).tap do |account|
        if profile.values.any?(&:present?) || account.community_code_of_conduct_accepted_at.present?
          Community::CommunityUser.create!(user: account, **profile)
        end
      end
    end
  end
end
