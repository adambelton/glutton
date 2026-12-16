class CreatePostDeployRuns < ActiveRecord::Migration[8.1]
  def change
    create_table :post_deploy_runs do |t|
      t.string :commit_sha, null: false
      t.datetime :checked_at
      t.integer :rating_assessment_jobs_queued
      t.integer :glutton_profile_refreshes_requested
      t.timestamps
      t.index :commit_sha, unique: true
      t.check_constraint "rating_assessment_jobs_queued >= 0 AND glutton_profile_refreshes_requested >= 0",
        name: "post_deploy_runs_nonnegative_work_counts"
    end
  end
end
