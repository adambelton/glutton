class AddScoreSourceToRatingQualities < ActiveRecord::Migration[8.1]
  def up
    add_column :rating_qualities, :score_source, :string

    execute <<~SQL
      CREATE FUNCTION populate_rating_quality_score_source() RETURNS trigger
      LANGUAGE plpgsql AS $$
      BEGIN
        NEW.score_source := CASE NEW.classification
          WHEN 'unexpressed' THEN 'rating'
          WHEN 'explicitly_expressed' THEN 'rating_journal'
          WHEN 'implicitly_expressed' THEN
            CASE WHEN EXISTS (
              SELECT 1
              FROM rating_quality_evals
              WHERE id = NEW.rating_quality_eval_id
                AND output #> ARRAY['implicit_assessment', 'determinations', NEW.quality_id::text] IS NOT NULL
            ) THEN 'glutton_profile' ELSE 'rating_journal' END
        END;
        RETURN NEW;
      END;
      $$;

      CREATE TRIGGER populate_rating_quality_score_source
      BEFORE INSERT OR UPDATE OF score_source ON rating_qualities
      FOR EACH ROW WHEN (NEW.score_source IS NULL)
      EXECUTE FUNCTION populate_rating_quality_score_source();

      UPDATE rating_qualities SET score_source = NULL WHERE score_source IS NULL;
    SQL

    change_column_null :rating_qualities, :score_source, false
    add_check_constraint :rating_qualities, "score_source IN ('rating_journal', 'glutton_profile', 'rating')",
      name: "rating_qualities_score_source"
  end

  def down
    execute "DROP TRIGGER populate_rating_quality_score_source ON rating_qualities"
    execute "DROP FUNCTION populate_rating_quality_score_source()"
    remove_check_constraint :rating_qualities, name: "rating_qualities_score_source"
    remove_column :rating_qualities, :score_source
  end
end
