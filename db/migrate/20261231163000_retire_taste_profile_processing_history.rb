class RetireTasteProfileProcessingHistory < ActiveRecord::Migration[8.1]
  def up
    authorised = ENV["GLUTTON_PROFILE_RETIREMENT"] == "20261231163000"
    if Rails.env.production? && !authorised
      raise ActiveRecord::MigrationError, "Follow docs/operations/profile_cutover.md"
    end

    execute "SET LOCAL lock_timeout = '5s'"
    execute "LOCK TABLE taste_profile_revisions, taste_profile_syntheses, taste_profile_inferences IN ACCESS EXCLUSIVE MODE"
    if !authorised && select_value("SELECT EXISTS (SELECT FROM taste_profile_syntheses)")
      raise ActiveRecord::MigrationError, "Verify Profile observations and recovery before retirement"
    end
    verify_publications!

    # Replace the old cascading link. Revisions now belong directly to the Profile.
    remove_foreign_key :taste_profile_revisions, :taste_profile_syntheses
    change_column_null :taste_profile_revisions, :taste_profile_synthesis_id, true
    execute "UPDATE taste_profile_revisions SET taste_profile_synthesis_id = NULL"
    remove_column :taste_profile_revisions, :notes
    execute "DELETE FROM taste_profile_syntheses"
    remove_columns :taste_profile_syntheses, :input, :output

    change_table :taste_profile_syntheses do |t|
      t.bigint :taste_profile_inference_id
      t.string :processing_policy_version, null: false
      t.text :normalized_summary
      t.jsonb :annotations, null: false
      t.jsonb :citation_evidence
      t.index [ :taste_profile_id, :taste_profile_inference_id, :processing_policy_version ],
        name: :profile_synthesis_candidates
      t.check_constraint <<~SQL, name: :profile_synthesis_shape
        processing_policy_version <> '' AND jsonb_typeof(annotations) = 'array'
        AND (citation_evidence IS NULL OR jsonb_typeof(citation_evidence) = 'array')
        AND (taste_profile_inference_id IS NOT NULL OR
          (citation_evidence IS NOT NULL AND jsonb_array_length(citation_evidence) < 2
           AND normalized_summary IS NULL AND annotations = '[]'::jsonb))
      SQL
    end
    add_foreign_key :taste_profile_syntheses, :taste_profile_inferences,
      column: [ :taste_profile_id, :taste_profile_inference_id ], primary_key: [ :taste_profile_id, :id ]
    add_foreign_key :taste_profile_revisions, :taste_profile_syntheses,
      column: [ :taste_profile_id, :taste_profile_synthesis_id ], primary_key: [ :taste_profile_id, :id ]
  end

  def down
    raise ActiveRecord::IrreversibleMigration, "Restore the verified drained snapshot and matching clients"
  end

  private

  def verify_publications!
    if select_value(<<~SQL)
      SELECT EXISTS (SELECT FROM taste_profile_inferences) OR EXISTS (
        SELECT FROM taste_profile_revisions r FULL JOIN taste_profile_syntheses s
          ON (r.taste_profile_id,r.taste_profile_synthesis_id) = (s.taste_profile_id,s.id)
        WHERE r.id IS NULL OR s.id IS NULL
          OR (r.profile,r.summary,r.annotations,r.journal_references) IS DISTINCT FROM
             (s.output->>'profile',s.output->>'summary',COALESCE(s.output->'annotations','[]'::jsonb), (
                SELECT COALESCE(jsonb_agg(jsonb_build_object(
                  'film_id',n->'film_id','rating_id',n->'rating_id',
                  'film_title',n->'film_title','film_release_date',n->'film_release_date') ORDER BY position),'[]'::jsonb)
                FROM jsonb_array_elements(s.output->'evidence') WITH ORDINALITY AS notes(n,position)
              ))
          OR r.notes IS DISTINCT FROM (
            SELECT COALESCE(jsonb_agg(jsonb_build_object('film_id',n->'film_id','text',n->'text') ORDER BY position),'[]'::jsonb)
            FROM jsonb_array_elements(s.output->'evidence') WITH ORDINALITY AS notes(n,position)
          )
          OR (r.profile = '' AND (s.output->'synthesis' = 'null'::jsonb) IS DISTINCT FROM
            ((SELECT count(DISTINCT n->'film_id') FROM jsonb_array_elements(s.output->'evidence') n) < 2))
      ) OR EXISTS (
        SELECT FROM taste_profile_revisions v JOIN taste_profiles p ON p.id=v.taste_profile_id
        JOIN taste_profile_syntheses s ON s.id=v.taste_profile_synthesis_id
        CROSS JOIN LATERAL jsonb_array_elements(s.output->'evidence') n
        LEFT JOIN ratings r ON r.id=(n->>'rating_id')::bigint LEFT JOIN rating_films f ON f.id=r.rating_film_id
        WHERE (r.notes,f.film_id,f.user_id) IS DISTINCT FROM (n->>'text',(n->>'film_id')::bigint,p.user_id)
      )
    SQL
      raise ActiveRecord::MigrationError, "Expected complete Profile observations with original owner and evidence"
    end
  end
end
