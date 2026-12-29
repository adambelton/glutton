class VersionRegistryFilmQualities < ActiveRecord::Migration[8.1]
  def up
    # Both services can run db:prepare automatically. Only the isolated executor
    # named in the cutover plan may change authority in production.
    if Rails.env.production? && ENV["GLUTTON_REGISTRY_CUTOVER"] != "20261228120000"
      raise ActiveRecord::MigrationError, "Drain both services and follow docs/operations/registry_attribution_cutover.md"
    end

    execute "SET LOCAL lock_timeout = '5s'"
    create_table :film_quality_judgments do |t|
      t.references :film, null: false, foreign_key: true, index: false
      t.string :inference_policy_version, null: false
      t.string :model, null: false
      t.jsonb :input, null: false
      t.jsonb :support, null: false
      t.jsonb :provenance, null: false
      t.timestamps
      t.index [ :id, :film_id ], unique: true
      t.index [ :film_id, :inference_policy_version, :id ], name: :film_judgment_candidates
      t.check_constraint <<~SQL, name: :film_judgment_shape
        inference_policy_version <> '' AND model <> '' AND
        jsonb_typeof(input) = 'object' AND input ?& ARRAY['source','definitions','questions','state'] AND
        jsonb_typeof(support) = 'object' AND support <> '{}' AND
        jsonb_typeof(provenance) = 'object' AND provenance ?& ARRAY['question_policy','business_operation_id']
      SQL
    end

    add_column :film_quality_assessments, :film_quality_judgment_id, :bigint
    add_column :film_quality_assessments, :selection_policy_version, :string
    add_foreign_key :film_quality_assessments, :film_quality_judgments,
      column: [ :film_quality_judgment_id, :film_id ], primary_key: [ :id, :film_id ]
    add_index :film_quality_assessments, [ :film_quality_judgment_id, :selection_policy_version, :id ],
      name: :film_assessment_candidates
    replace_output_constraint

    create_table :film_quality_sets do |t|
      t.references :film, null: false, foreign_key: true, index: false
      t.bigint :film_quality_assessment_id
      t.string :acceptance_policy_version
      t.datetime :accepted_at
      t.datetime :baseline_observed_at
      t.index [ :id, :film_id ], unique: true
      t.index [ :film_id, :id ]
      t.index :film_quality_assessment_id
      t.index :film_id, unique: true, where: "baseline_observed_at IS NOT NULL", name: :one_observed_film_quality_set
      t.check_constraint <<~SQL, name: :film_quality_set_origin
        (baseline_observed_at IS NOT NULL AND accepted_at IS NULL AND
         film_quality_assessment_id IS NULL AND acceptance_policy_version IS NULL) OR
        (baseline_observed_at IS NULL AND accepted_at IS NOT NULL AND
         film_quality_assessment_id IS NOT NULL AND COALESCE(acceptance_policy_version, '') <> '')
      SQL
    end
    add_foreign_key :film_quality_sets, :film_quality_assessments,
      column: [ :film_quality_assessment_id, :film_id ], primary_key: [ :id, :film_id ]
    add_column :films, :current_film_quality_set_id, :bigint
    add_column :film_qualities, :film_quality_set_id, :bigint
    observe_baseline
    change_column_null :film_qualities, :film_quality_set_id, false
    add_index :film_qualities, [ :film_quality_set_id, :quality_id ], unique: true
    add_foreign_key :film_qualities, :film_quality_sets,
      column: [ :film_quality_set_id, :film_id ], primary_key: [ :id, :film_id ]
    add_index :films, :current_film_quality_set_id
    add_foreign_key :films, :film_quality_sets,
      column: [ :current_film_quality_set_id, :id ], primary_key: [ :id, :film_id ]
    remove_index :film_qualities, column: [ :film_id, :quality_id ]
  end

  def down
    raise ActiveRecord::IrreversibleMigration, "Restore the gated backup or roll forward to preserve attribution history"
  end

  # Only ungrouped rows are evidence of a baseline. Never promote old assessments.
  def observe_baseline
    execute <<~SQL
      INSERT INTO film_quality_sets (film_id, baseline_observed_at)
      SELECT DISTINCT film_id, CURRENT_TIMESTAMP FROM film_qualities WHERE film_quality_set_id IS NULL
      ON CONFLICT (film_id) WHERE baseline_observed_at IS NOT NULL DO NOTHING;

      UPDATE film_qualities q SET film_quality_set_id = s.id FROM film_quality_sets s
      WHERE s.baseline_observed_at IS NOT NULL AND s.film_id = q.film_id AND q.film_quality_set_id IS NULL;

      UPDATE films f SET current_film_quality_set_id = s.id FROM film_quality_sets s
      WHERE s.baseline_observed_at IS NOT NULL AND s.film_id = f.id AND f.current_film_quality_set_id IS NULL;
    SQL
  end

  private

  def replace_output_constraint
    name = "film_quality_assessments_completed_output"
    legacy = connection.check_constraints(:film_quality_assessments).find { |check| check.name == name }.expression
    remove_check_constraint(:film_quality_assessments, name:)
    add_check_constraint(:film_quality_assessments, <<~SQL, name:)
      (film_quality_judgment_id IS NULL AND selection_policy_version IS NULL AND (#{legacy})) OR
      (film_quality_judgment_id IS NOT NULL AND COALESCE(selection_policy_version, '') <> '' AND
       input = '[]' AND jsonb_typeof(output) = 'object' AND
       output ?& ARRAY['assessed_at','source','definitions','categories','minimum_support','evidence',
                       'selected_quality_ids','selection_decisions','status'] AND
       output @> '{"status":"completed"}' AND jsonb_typeof(output->'selected_quality_ids') = 'array' AND
       jsonb_typeof(output->'selection_decisions') = 'array')
    SQL
  end
end
