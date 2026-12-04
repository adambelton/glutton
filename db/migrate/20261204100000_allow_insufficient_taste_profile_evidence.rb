class AllowInsufficientTasteProfileEvidence < ActiveRecord::Migration[8.1]
  def up
    remove_check_constraint :taste_profile_revision_evals, name: "taste_profile_revision_evals_completed_output"
    add_check_constraint :taste_profile_revision_evals, <<~SQL.squish, name: "taste_profile_revision_evals_completed_output"
      jsonb_typeof(output) = 'object' AND output ?& ARRAY['evidence', 'profile', 'synthesis', 'trace_id']
      AND jsonb_typeof(output->'evidence') = 'array' AND jsonb_typeof(output->'profile') = 'string'
      AND (
        (output->'evidence' = '[]'::jsonb AND output->>'profile' = '' AND output->'synthesis' = 'null'::jsonb) OR
        (output->'evidence' <> '[]'::jsonb AND output->>'profile' <> '' AND jsonb_typeof(output->'synthesis') = 'object') OR
        (output->'evidence' <> '[]'::jsonb AND output->>'profile' = ''
          AND output @> '{"summary":"","annotations":[]}'::jsonb AND output->'annotations' = '[]'::jsonb
          AND (output->'synthesis' = 'null'::jsonb OR jsonb_typeof(output->'synthesis') = 'object'))
      )
    SQL
  end

  def down
    raise ActiveRecord::IrreversibleMigration, "Published profiles may contain assessed evidence without a narrative"
  end
end
