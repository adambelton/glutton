class RetireRegistryProcessingHistory < ActiveRecord::Migration[8.1]
  def up
    authorised = ENV["GLUTTON_REGISTRY_RETIREMENT"] == "20261230120000"
    if Rails.env.production? && !authorised
      raise ActiveRecord::MigrationError, "Follow docs/operations/registry_attribution_cutover.md before retirement"
    end

    execute "SET LOCAL lock_timeout = '5s'"
    execute "LOCK TABLE films, film_quality_sets, film_qualities, film_quality_assessments, film_quality_judgments IN ACCESS EXCLUSIVE MODE"
    if !authorised && select_value("SELECT EXISTS (SELECT FROM film_quality_assessments) OR EXISTS (SELECT FROM film_qualities)")
      raise ActiveRecord::MigrationError, "Verify the baseline and recovery point before retiring Registry assessments"
    end

    # The two migration commands have a deliberate verification stop between them.
    # Reject any publication or new processing since the catalogue was isolated.
    if select_value(<<~SQL)
      SELECT EXISTS (SELECT FROM film_quality_judgments) OR EXISTS (
        SELECT FROM film_quality_sets s JOIN films f ON f.id = s.film_id
        WHERE s.baseline_observed_at IS NULL OR f.current_film_quality_set_id IS DISTINCT FROM s.id
          OR NOT EXISTS (SELECT FROM film_qualities q WHERE q.film_quality_set_id = s.id)
      ) OR EXISTS (
        SELECT FROM film_qualities q JOIN films f ON f.id = q.film_id
        WHERE f.current_film_quality_set_id IS DISTINCT FROM q.film_quality_set_id
      )
    SQL
      raise ActiveRecord::MigrationError, "Expected only verified current observed sets"
    end

    # PostgreSQL drops the old composite references with their local columns.
    remove_columns :film_qualities, :film_quality_assessment_id, :film_id
    add_foreign_key :film_qualities, :film_quality_sets

    execute "DELETE FROM film_quality_assessments WHERE film_quality_judgment_id IS NULL"
    remove_check_constraint :film_quality_assessments, name: :film_quality_assessments_completed_output
    remove_column :film_quality_assessments, :input
    change_column_null :film_quality_assessments, :film_quality_judgment_id, false
    change_column_null :film_quality_assessments, :selection_policy_version, false
    add_check_constraint :film_quality_assessments, <<~SQL, name: :film_selection_shape
      selection_policy_version <> '' AND jsonb_typeof(output) = 'object' AND
      output ?& ARRAY['categories','minimum_support','selection_decisions','tmdb_metadata'] AND
      jsonb_typeof(output->'categories') = 'array' AND
      jsonb_typeof(output->'minimum_support') = 'number' AND
      jsonb_typeof(output->'selection_decisions') = 'array'
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration, "Legacy processing evidence requires the verified pre-cutover backup"
  end
end
