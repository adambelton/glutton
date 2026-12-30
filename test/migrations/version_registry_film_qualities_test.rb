require "test_helper"
require Rails.root.join("db/migrate/20261020130000_create_films")
require Rails.root.join("db/migrate/20261029130000_create_film_quality_catalogue")
require Rails.root.join("db/migrate/20261228120000_version_registry_film_qualities")
require Rails.root.join("db/migrate/20261230120000_retire_registry_processing_history")

class VersionRegistryFilmQualitiesTest < ActiveSupport::TestCase
  test "automatic production preparation stops before changing authority" do
    previous = ENV.delete("GLUTTON_REGISTRY_CUTOVER")
    retirement = ENV.delete("GLUTTON_REGISTRY_RETIREMENT")
    original = Rails.env
    Rails.env = "production"
    assert_raises(ActiveRecord::MigrationError) { VersionRegistryFilmQualities.new.up }
    assert_raises(ActiveRecord::MigrationError) { RetireRegistryProcessingHistory.new.up }
  ensure
    Rails.env = original
    ENV["GLUTTON_REGISTRY_CUTOVER"] = previous
    ENV["GLUTTON_REGISTRY_RETIREMENT"] = retirement
  end

  test "observing populated manual mixed and unapplied history preserves every original identity on repeat" do
    previous = ENV.delete("GLUTTON_REGISTRY_RETIREMENT")
    @connection = ActiveRecord::Base.connection
    original = @connection.schema_search_path
    schema = "registry_cutover_#{Process.pid}"
    @connection.create_schema(schema)
    @connection.schema_search_path = schema
    ActiveRecord::Migration.suppress_messages do
      CreateFilms.new.migrate(:up)
      CreateFilmQualityCatalogue.new.migrate(:up)
      populate_legacy_catalogue
      migration = VersionRegistryFilmQualities.new
      migration.migrate(:up)
      heads = rows("SELECT id, current_film_quality_set_id FROM films ORDER BY id")
      assert_equal [ 1, 2 ], heads.select(&:last).map(&:first)
      assert_equal 2, heads.filter_map(&:last).uniq.size
      migration.observe_baseline
      assert_equal heads, rows("SELECT id, current_film_quality_set_id FROM films ORDER BY id")
    end

    assert_equal [ [ 1, nil, nil, nil, true ], [ 2, nil, nil, nil, true ] ], rows(<<~SQL)
      SELECT film_id, film_quality_assessment_id, accepted_at, acceptance_policy_version,
             baseline_observed_at IS NOT NULL FROM film_quality_sets ORDER BY film_id
    SQL
    assert_empty rows("SELECT id FROM film_quality_judgments")
    assert_empty rows("SELECT id FROM film_quality_assessments WHERE film_quality_judgment_id IS NOT NULL OR selection_policy_version IS NOT NULL")
    assert_same_rows "SELECT id, film_id, input, output FROM original_proposals",
      "SELECT id, film_id, input, output FROM film_quality_assessments"
    fields = "film_id, quality_id, film_quality_assessment_id"
    current = "FROM film_qualities q JOIN films f ON f.id = q.film_id AND f.current_film_quality_set_id = q.film_quality_set_id"
    assert_same_rows "SELECT #{fields} FROM original_members", "SELECT #{fields} #{current}"
    assert_same_rows "SELECT * FROM original_members", "SELECT q.id, #{fields}, q.created_at, q.updated_at #{current}"
    assert_same_rows "SELECT id FROM films EXCEPT SELECT film_id FROM original_members",
      "SELECT id FROM films EXCEPT SELECT film_id #{current}"
    assert_empty rows("SELECT id FROM film_qualities WHERE film_quality_set_id IS NULL")
    retirement = RetireRegistryProcessingHistory.new
    assert_raises(ActiveRecord::MigrationError) { retirement.migrate(:up) }
    assert_equal 4, rows("SELECT id FROM film_quality_assessments").size
    ENV["GLUTTON_REGISTRY_RETIREMENT"] = "20261230120000"
    @connection.execute("UPDATE films SET current_film_quality_set_id = NULL WHERE id = 1")
    assert_raises(ActiveRecord::MigrationError) { retirement.migrate(:up) }
    assert_equal 4, rows("SELECT id FROM film_quality_assessments").size
    migration = VersionRegistryFilmQualities.new
    ActiveRecord::Migration.suppress_messages do
      migration.observe_baseline
      retirement.migrate(:up)
    end

    assert_empty rows("SELECT id FROM film_quality_assessments")
    assert_empty rows("SELECT id FROM film_quality_judgments")
    assert_equal %w[created_at film_quality_set_id id quality_id updated_at], @connection.columns(:film_qualities).map(&:name).sort
    refute @connection.column_exists?(:film_quality_assessments, :input)
    assert_same_rows "SELECT id, film_id, quality_id, created_at, updated_at FROM original_members", <<~SQL
      SELECT q.id, s.film_id, q.quality_id, q.created_at, q.updated_at
      FROM film_qualities q JOIN film_quality_sets s ON s.id = q.film_quality_set_id
      JOIN films f ON f.id = s.film_id AND f.current_film_quality_set_id = s.id
      WHERE s.baseline_observed_at IS NOT NULL AND s.film_quality_assessment_id IS NULL
    SQL
  ensure
    ENV["GLUTTON_REGISTRY_RETIREMENT"] = previous
    @connection.schema_search_path = original
    @connection.drop_schema(schema, if_exists: true)
    @connection.schema_cache.clear!
  end

  private

  def rows(sql)
    @connection.select_rows(sql)
  end

  def assert_same_rows(before, after)
    assert_empty rows("(#{before}) EXCEPT ALL (#{after})")
    assert_empty rows("(#{after}) EXCEPT ALL (#{before})")
  end

  def populate_legacy_catalogue
    @connection.execute <<~SQL
      ALTER TABLE film_quality_evals RENAME TO film_quality_assessments;
      ALTER TABLE film_quality_assessments RENAME CONSTRAINT film_quality_evals_completed_output TO film_quality_assessments_completed_output;
      ALTER TABLE film_qualities RENAME COLUMN film_quality_eval_id TO film_quality_assessment_id;
      INSERT INTO films(id,title,created_at,updated_at)
        SELECT i, 'Film ' || i, now(), now() FROM generate_series(1,5) i;
      INSERT INTO quality_categories(id,name,created_at,updated_at) VALUES (1,'Category',now(),now());
      INSERT INTO qualities(id,name,quality_category_id,created_at,updated_at)
        SELECT i, 'Quality ' || i, 1, now(), now() FROM generate_series(1,3) i;
      INSERT INTO film_quality_assessments(id,film_id,input,output,created_at,updated_at)
        SELECT i, owner, '[{"original":true}]',
          '{"source":{"wikipedia_context":{}},"definitions":[],"categories":[],"question_policy":{},
            "minimum_support":0.6,"model":"legacy","support":{},"evidence":{},"assessed_at":"legacy",
            "input_tokens":0,"calculated_cost_usd":null,"calls":[],"call_count":0,
            "selection_decisions":[],"usage_complete":false}'::jsonb ||
          jsonb_build_object('status',status,'selected_quality_ids',selected), now(), now()
        FROM (VALUES (10,2,'completed','[1]'::jsonb),(11,2,'completed','[2]'::jsonb),
          (12,3,'completed','[]'::jsonb),(13,4,'failed','[]'::jsonb)) a(i,owner,status,selected);
      INSERT INTO film_qualities(id,film_id,quality_id,film_quality_assessment_id,created_at,updated_at)
        VALUES (91,1,1,NULL,now(),now()),(92,2,1,10,now(),now()),(93,2,2,11,now(),now()),(94,2,3,NULL,now(),now());
      CREATE TABLE original_members AS SELECT * FROM film_qualities;
      CREATE TABLE original_proposals AS SELECT * FROM film_quality_assessments;
    SQL
  end
end
