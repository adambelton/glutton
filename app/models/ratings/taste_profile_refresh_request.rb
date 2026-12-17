module Ratings
  class TasteProfileRefreshRequest < ApplicationRecord
    belongs_to :user, class_name: "Identity::User"

    def self.request_or_supersede!(user_id:)
      ActivityMonitoring.current_operation_span&.profile_refresh_requested
      upsert({ user_id:, generation: SecureRandom.uuid, processing_job_id: nil, processing_generation: nil,
        updated_at: Time.current }, unique_by: :user_id)
    end

    def self.request_unless_pending!(user_id:)
      result = insert_all([ { user_id:, generation: SecureRandom.uuid } ], unique_by: :user_id, returning: %w[id])
      ActivityMonitoring.current_operation_span&.profile_refresh_requested if result.any?
      result.any?
    end

    def begin_processing!(job_id:)
      current_generation.update_all(processing_job_id: job_id, processing_generation: generation)
    end

    def finish_processing!(job_id:)
      current_generation.where(processing_job_id: job_id).update_all(processing_job_id: nil, processing_generation: nil)
    end

    def processing?
      return false unless processing_job_id.present? && processing_generation == generation

      GoodJob::Job.running.find_by(id: processing_job_id)&.running? == true
    end

    def acknowledge!
      current_generation.delete_all
    end

    private

    def current_generation
      self.class.where(id:, generation:)
    end
  end
end
