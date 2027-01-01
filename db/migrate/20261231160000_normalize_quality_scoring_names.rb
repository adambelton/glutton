class NormalizeQualityScoringNames < ActiveRecord::Migration[8.1]
  def up
    if Rails.env.production? && ENV["GLUTTON_PROFILE_CUTOVER"] != "20261231160000"
      raise ActiveRecord::MigrationError, "Follow docs/operations/profile_cutover.md"
    end

    execute "SET LOCAL lock_timeout = '5s'"
    execute "LOCK TABLE good_jobs IN ACCESS EXCLUSIVE MODE"
    rename_column :film_quality_judgments, :support, :probabilities
    rename_table :rating_evidence_judgments, :rating_quality_judgments
    rename_table :rating_quality_reassessment_requests, :rating_quality_scoring_requests
    rename_index :rating_quality_scoring_requests, :index_rating_quality_reassessments_on_profile_revision,
      :index_rating_quality_scoring_requests_on_profile_revision

    # All producers and workers must be stopped. Finished jobs and every
    # execution are historical evidence, including failed attempts.
    if select_value(<<~'SQL')
      SELECT EXISTS (
        SELECT FROM good_jobs WHERE finished_at IS NULL AND
          (queue_name = 'ratings_assessment' OR job_class IN
            ('Ratings::AssessRatingQualitiesJob', 'Ratings::ReassessRatingQualitiesJob')) AND
          (queue_name IS DISTINCT FROM 'ratings_assessment' OR locked_by_id IS NOT NULL OR locked_at IS NOT NULL
           OR serialized_params->>'job_class' IS DISTINCT FROM job_class
           OR serialized_params->>'queue_name' IS DISTINCT FROM queue_name
           OR serialized_params ?| ARRAY['good_job_labels','good_job_concurrency_key']
           OR CASE job_class
             WHEN 'Ratings::AssessRatingQualitiesJob' THEN
               (serialized_params->'arguments')::text !~ '^\[[0-9]+\]$'
               OR concurrency_key IS DISTINCT FROM job_class
               OR NOT ('ratings-assessment:' || (serialized_params#>>'{arguments,0}') = ANY(labels))
             WHEN 'Ratings::ReassessRatingQualitiesJob' THEN
               (serialized_params->'arguments')::text !~ '^\[[0-9]+, [0-9]+\]$'
               OR concurrency_key IS DISTINCT FROM job_class
               OR NOT ('ratings-reassessment:' || (serialized_params#>>'{arguments,0}') = ANY(labels))
             WHEN 'Ratings::RefreshTasteProfileJob' THEN
               jsonb_array_length(serialized_params->'arguments') <> 2
               OR jsonb_typeof(serialized_params#>'{arguments,1,manual}') <> 'boolean'
             WHEN 'Ratings::DispatchPendingProfileRefreshesJob' THEN serialized_params->'arguments' <> '[]'::jsonb
             ELSE true
           END IS DISTINCT FROM false)
      )
    SQL
      raise ActiveRecord::MigrationError, "Stop and reconcile unexpected pending Ratings jobs"
    end

    execute <<~SQL
      WITH pending AS (
        SELECT id, serialized_params#>>'{arguments,0}' AS subject,
          CASE job_class
            WHEN 'Ratings::AssessRatingQualitiesJob' THEN 'Ratings::ScoreRatingQualitiesJob'
            WHEN 'Ratings::ReassessRatingQualitiesJob' THEN 'Ratings::ScoreRatingQualitiesForUserJob'
            ELSE job_class
          END AS target
        FROM good_jobs WHERE queue_name = 'ratings_assessment' AND finished_at IS NULL
      )
      UPDATE good_jobs j SET job_class = target, queue_name = 'ratings',
        serialized_params = serialized_params || jsonb_build_object('job_class', target, 'queue_name', 'ratings'),
        concurrency_key = CASE WHEN job_class <> target THEN target ELSE concurrency_key END,
        labels = CASE job_class
          WHEN 'Ratings::AssessRatingQualitiesJob' THEN
            array_replace(labels, 'ratings-assessment:' || subject, 'ratings-scoring:' || subject)
          WHEN 'Ratings::ReassessRatingQualitiesJob' THEN
            array_replace(labels, 'ratings-reassessment:' || subject, 'ratings-scoring-user:' || subject)
          ELSE labels END
      FROM pending WHERE j.id = pending.id
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration, "Restore the verified drained snapshot and matching clients"
  end
end
