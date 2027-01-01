class ObserveTasteProfileRevisions < ActiveRecord::Migration[8.1]
  def up
    execute "SET LOCAL lock_timeout = '5s'"
    execute "LOCK TABLE taste_profile_revisions, taste_profile_syntheses IN ACCESS EXCLUSIVE MODE"
    # A user deletion reaches revisions directly and scoring through rating films.
    # Allow either cascade to finish first, while still requiring integrity at commit.
    %i[rating_quality_judgments rating_quality_assessments].each do |table|
      link = connection.foreign_keys(table).find { |key| key.to_table == "taste_profile_revisions" }
      execute "ALTER TABLE #{quote_table_name(table)} ALTER CONSTRAINT #{quote_column_name(link.name)} DEFERRABLE INITIALLY DEFERRED"
    end
    add_foreign_key :taste_profile_revisions, :taste_profiles, on_delete: :cascade
    add_column :taste_profile_revisions, :summary, :text
    add_column :taste_profile_revisions, :journal_references, :jsonb
    execute <<~SQL
      UPDATE taste_profile_revisions r
      SET summary = s.output->>'summary', journal_references = (
        SELECT COALESCE(jsonb_agg(jsonb_build_object(
          'film_id',n->'film_id','rating_id',n->'rating_id',
          'film_title',n->'film_title','film_release_date',n->'film_release_date') ORDER BY position),'[]'::jsonb)
        FROM jsonb_array_elements(s.output->'evidence') WITH ORDINALITY AS notes(n,position)
      )
      FROM taste_profile_syntheses s
      WHERE (r.taste_profile_id,r.taste_profile_synthesis_id) = (s.taste_profile_id,s.id)
    SQL
    change_column_null :taste_profile_revisions, :journal_references, false
    add_check_constraint :taste_profile_revisions, "jsonb_typeof(journal_references) = 'array'", name: :profile_revision_references
  end

  def down
    raise ActiveRecord::IrreversibleMigration, "Restore the verified drained snapshot and matching clients"
  end
end
