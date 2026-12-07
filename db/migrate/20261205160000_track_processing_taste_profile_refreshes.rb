class TrackProcessingTasteProfileRefreshes < ActiveRecord::Migration[8.1]
  def change
    add_column :taste_profile_refresh_requests, :processing_job_id, :uuid
    add_column :taste_profile_refresh_requests, :processing_generation, :uuid
  end
end
