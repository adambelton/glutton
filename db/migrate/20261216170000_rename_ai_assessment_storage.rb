class RenameAiAssessmentStorage < ActiveRecord::Migration[8.1]
  TABLES = {
    film_quality_evals: :film_quality_assessments,
    rating_quality_evals: :rating_quality_assessments,
    taste_profile_revision_evals: :taste_profile_syntheses
  }.freeze

  COLUMNS = {
    film_qualities: %i[film_quality_eval_id film_quality_assessment_id],
    rating_qualities: %i[rating_quality_eval_id rating_quality_assessment_id],
    taste_profile_revisions: %i[taste_profile_revision_eval_id taste_profile_synthesis_id]
  }.freeze

  INDEXES = {
    index_film_quality_evals_on_film_id: :index_film_quality_assessments_on_film_id,
    index_film_quality_evals_on_id_and_film_id: :index_film_quality_assessments_on_id_and_film_id,
    index_rating_quality_evals_on_rating_id: :index_rating_quality_assessments_on_rating_id,
    index_rating_quality_evals_on_id_and_rating_id: :index_rating_quality_assessments_on_id_and_rating_id,
    index_taste_profile_revision_evals_on_taste_profile_id_and_id: :index_taste_profile_syntheses_on_taste_profile_id_and_id,
    index_film_qualities_on_film_quality_eval_id: :index_film_qualities_on_film_quality_assessment_id,
    index_rating_qualities_on_evaluation_and_quality: :index_rating_qualities_on_assessment_and_quality,
    idx_on_taste_profile_revision_eval_id_b84bbacd05: :index_taste_profile_revisions_on_taste_profile_synthesis_id
  }.freeze

  def up
    rename_storage(TABLES, COLUMNS, INDEXES)
    replace_score_source_function(:rating_quality_assessments, :rating_quality_assessment_id)
  end

  def down
    rename_storage(TABLES.invert, COLUMNS.transform_values(&:reverse), INDEXES.invert)
    replace_score_source_function(:rating_quality_evals, :rating_quality_eval_id)
  end

  private

  def rename_storage(tables, columns, indexes)
    execute "SET LOCAL lock_timeout = '2s'"
    execute "SET LOCAL statement_timeout = '15s'"
    relations = (tables.keys + columns.keys).map { |table| quote_table_name(table) }.join(", ")
    execute "LOCK TABLE #{relations} IN ACCESS EXCLUSIVE MODE NOWAIT"

    tables.each do |previous, replacement|
      execute "ALTER TABLE #{quote_table_name(previous)} RENAME TO #{quote_table_name(replacement)}"
      %w[pkey input_calls completed_output].each do |suffix|
        execute "ALTER TABLE #{quote_table_name(replacement)} RENAME CONSTRAINT " \
          "#{quote_column_name("#{previous}_#{suffix}")} TO #{quote_column_name("#{replacement}_#{suffix}")}"
      end
      execute "ALTER SEQUENCE #{quote_table_name("#{previous}_id_seq")} RENAME TO #{quote_table_name("#{replacement}_id_seq")}"
    end

    columns.each do |table, (previous, replacement)|
      execute "ALTER TABLE #{quote_table_name(table)} RENAME COLUMN #{quote_column_name(previous)} TO #{quote_column_name(replacement)}"
    end
    indexes.each do |previous, replacement|
      execute "ALTER INDEX #{quote_table_name(previous)} RENAME TO #{quote_table_name(replacement)}"
    end
  end

  def replace_score_source_function(assessment_table, assessment_column)
    execute <<~SQL
      CREATE OR REPLACE FUNCTION populate_rating_quality_score_source() RETURNS trigger
      LANGUAGE plpgsql AS $$
      BEGIN
        NEW.score_source := CASE NEW.classification
          WHEN 'unexpressed' THEN 'rating'
          WHEN 'explicitly_expressed' THEN 'rating_journal'
          WHEN 'implicitly_expressed' THEN
            CASE WHEN EXISTS (
              SELECT 1
              FROM #{assessment_table}
              WHERE id = NEW.#{assessment_column}
                AND output #> ARRAY['implicit_assessment', 'determinations', NEW.quality_id::text] IS NOT NULL
            ) THEN 'glutton_profile' ELSE 'rating_journal' END
        END;
        RETURN NEW;
      END;
      $$;
    SQL
  end
end
