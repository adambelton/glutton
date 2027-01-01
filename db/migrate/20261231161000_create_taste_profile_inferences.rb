class CreateTasteProfileInferences < ActiveRecord::Migration[8.1]
  def change
    remove_index :taste_profile_revisions, [ :taste_profile_id, :id ]
    add_index :taste_profile_revisions, [ :taste_profile_id, :id ], unique: true

    create_table :taste_profile_inferences do |t|
      t.references :taste_profile, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.bigint :basis_revision_id
      t.string :inference_policy_version, null: false
      t.string :model, null: false
      t.jsonb :evidence, null: false
      t.jsonb :result, null: false
      t.jsonb :provenance, null: false
      t.timestamps

      t.index [ :taste_profile_id, :id ], unique: true
      t.index [ :taste_profile_id, :inference_policy_version, :id ], name: :profile_inference_candidates
      t.index [ :taste_profile_id, :basis_revision_id ]
      t.check_constraint <<~SQL, name: :profile_inference_shape
        inference_policy_version <> '' AND model <> ''
        AND jsonb_typeof(evidence) = 'array' AND jsonb_array_length(evidence) >= 2
        AND jsonb_typeof(result) = 'object' AND result ?& ARRAY['profile','summary','conclusions']
        AND jsonb_typeof(result->'profile') = 'string' AND jsonb_typeof(result->'summary') = 'string'
        AND jsonb_typeof(result->'conclusions') = 'array'
        AND jsonb_typeof(provenance) = 'object' AND provenance ?& ARRAY['business_operation_id','model','usage']
        AND (basis_revision_id IS NOT NULL) = (provenance ? 'basis')
      SQL
    end
    add_foreign_key :taste_profile_inferences, :taste_profile_revisions,
      column: [ :taste_profile_id, :basis_revision_id ], primary_key: [ :taste_profile_id, :id ]
  end
end
