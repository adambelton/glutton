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

    # These rows predate the generated-only application writer. Use a fixture
    # constructor with the real table constraints, as for a YAML fixture.
    class ObservedMember < ApplicationRecord
      self.table_name = "film_qualities"
    end

    # Construct pre-cutover catalogue fixtures, including manual and mixed origins.
    def observed_film_quality(film:, quality:)
      unless film.current_film_quality_set.present?
        film.create_current_film_quality_set!(film:, baseline_observed_at: Time.current)
        film.save!
      end
      row = ObservedMember.create!(film_quality_set_id: film.current_film_quality_set_id,
        quality_id: quality.id)
      Registry::FilmQuality.find(row.id)
    end

    # Construct historical data that cannot be produced by today's scoring rules.
    class ObservedScore < ApplicationRecord
      self.table_name = "rating_qualities"
    end

    def observed_rating_scores(rating, scores)
      set = rating.create_current_rating_quality_set!(rating:, comparison_at: Time.current, baseline_observed_at: Time.current)
      scores.each do |quality, (score_source, score)|
        ObservedScore.create!(rating_quality_set_id: set.id, quality_id: quality.id, score_source:, score:)
      end
      rating.save!
      set
    end

    # Non-transactional test teardown only. Break the pointer cycle before disposing of fixtures.
    def discard_quality_fixtures(film_ids)
      Registry::Film.where(id: film_ids).update_all(current_film_quality_set_id: nil)
      Registry::FilmQuality.where(film_quality_set_id: Registry::FilmQualitySet.where(film_id: film_ids)).delete_all
      Registry::FilmQualitySet.where(film_id: film_ids).delete_all
      Registry::FilmQualityAssessment.where(film_id: film_ids).delete_all
      Registry::FilmQualityJudgment.where(film_id: film_ids).delete_all
    end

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
