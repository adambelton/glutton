class RetireRatingProcessingHistory < ActiveRecord::Migration[8.1]
  def up
    authorised = ENV["GLUTTON_RATINGS_RETIREMENT"] == "20261231130000"
    if Rails.env.production? && !authorised
      raise ActiveRecord::MigrationError, "Follow docs/operations/ratings_scoring_cutover.md"
    end
    execute "SET LOCAL lock_timeout = '5s'"
    execute "LOCK TABLE ratings, rating_quality_sets, rating_qualities, rating_quality_assessments, rating_evidence_judgments IN ACCESS EXCLUSIVE MODE"
    if !authorised && select_value("SELECT EXISTS (SELECT FROM rating_quality_assessments)")
      raise ActiveRecord::MigrationError, "Verify observations and recovery before retiring Ratings processing"
    end

    if select_value(<<~SQL)
      SELECT EXISTS (SELECT FROM rating_evidence_judgments) OR EXISTS (
        SELECT FROM rating_quality_sets s FULL JOIN rating_quality_assessments a USING(id)
        WHERE s.baseline_observed_at IS NULL OR s.rating_id IS DISTINCT FROM a.rating_id
          OR s.comparison_at IS DISTINCT FROM a.created_at
          OR NOT EXISTS (SELECT FROM rating_qualities q WHERE q.rating_quality_assessment_id=a.id)
      ) OR EXISTS (
        SELECT FROM rating_qualities WHERE rating_quality_set_id <> rating_quality_assessment_id
      ) OR EXISTS (
        SELECT FROM ratings r WHERE current_rating_quality_set_id IS DISTINCT FROM
          (SELECT MAX(s.id) FROM rating_quality_sets s WHERE s.rating_id=r.id)
      )
    SQL
      raise ActiveRecord::MigrationError, "Expected verified observed groups and original authority only"
    end

    execute "DROP TRIGGER populate_rating_quality_score_source ON rating_qualities"
    execute "DROP FUNCTION populate_rating_quality_score_source()"
    remove_columns :rating_qualities, :classification, :rating_id, :rating_quality_assessment_id
    execute "DELETE FROM rating_quality_assessments"
    remove_columns :rating_quality_assessments, :input, :output
    change_table :rating_quality_assessments do |t|
      t.references :film_quality_set, foreign_key: true, null: false
      t.references :taste_profile_revision, foreign_key: true
      t.bigint :journal_judgment_id
      t.string :composition_policy_version, null: false
      t.jsonb :definitions, null: false
      t.jsonb :profile_origins, null: false
      t.jsonb :decisions, null: false
      t.index :journal_judgment_id
      t.index [ :rating_id, :composition_policy_version, :id ], name: :rating_assessment_candidates
      t.check_constraint <<~SQL, name: :rating_assessment_shape
        composition_policy_version <> '' AND jsonb_typeof(definitions)='object'
        AND jsonb_typeof(profile_origins)='object' AND jsonb_typeof(decisions)='object'
        AND (taste_profile_revision_id IS NOT NULL OR profile_origins='{}')
      SQL
    end
    remove_index :rating_quality_assessments, column: :rating_id
    add_foreign_key :rating_quality_assessments, :rating_evidence_judgments,
      column: [ :journal_judgment_id, :rating_id ], primary_key: [ :id, :rating_id ]
    add_foreign_key :rating_quality_sets, :rating_quality_assessments,
      column: [ :rating_quality_assessment_id, :rating_id ], primary_key: [ :id, :rating_id ]
  end

  def down
    raise ActiveRecord::IrreversibleMigration, "Restore the verified pre-cutover backup"
  end
end
