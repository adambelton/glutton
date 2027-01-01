require "test_helper"
require Rails.root.join("db/migrate/20261231162000_observe_taste_profile_revisions")
require Rails.root.join("db/migrate/20261231163000_retire_taste_profile_processing_history")

class RetireTasteProfileProcessingHistoryTest < ActiveSupport::TestCase
  test "observation preserves absent, empty and populated summaries and retirement retains only business history" do
    with_publications do
      expected = @db.select_rows("SELECT id,profile,annotations,created_at,updated_at FROM taste_profile_revisions ORDER BY id")
      observe
      assert_equal [ nil, "", "Preview" ], @db.select_values("SELECT summary FROM taste_profile_revisions ORDER BY id")
      assert_equal 3, @db.select_value("SELECT count(*) FROM taste_profile_syntheses")
      assert_raises(ActiveRecord::MigrationError) { retire(nil) }
      retire("20261231163000")
      assert_equal expected, @db.select_rows("SELECT id,profile,annotations,created_at,updated_at FROM taste_profile_revisions ORDER BY id")
      assert_equal 3, @db.select_value(<<~SQL)
        SELECT count(*) FROM taste_profile_revisions WHERE taste_profile_synthesis_id IS NULL
          AND journal_references = '[{"film_id":3,"rating_id":4,"film_title":"Original","film_release_date":null}]'
      SQL
      assert_equal 0, @db.select_value("SELECT count(*) FROM taste_profile_syntheses")
      assert_equal 0, @db.select_value("SELECT count(*) FROM taste_profile_inferences")
      refute @db.column_exists?(:taste_profile_revisions, :notes)
      refute @db.column_exists?(:taste_profile_syntheses, :output)
      refute @db.column_exists?(:taste_profile_syntheses, :input)
      @db.execute("DELETE FROM taste_profiles WHERE id=2")
      @db.execute("SET CONSTRAINTS ALL IMMEDIATE")
      assert_equal 0, @db.select_value("SELECT count(*) FROM taste_profile_revisions")
    end
  end

  test "an incorrect owner or changed projection prevents retirement even with the flag" do
    with_publications do
      observe
      @db.execute("UPDATE rating_films SET user_id=99")
      assert_raises(ActiveRecord::MigrationError) { retire("20261231163000") }
      @db.execute("UPDATE rating_films SET user_id=1")
      @db.execute("UPDATE taste_profile_revisions SET summary='' WHERE summary IS NULL")
      assert_raises(ActiveRecord::MigrationError) { retire("20261231163000") }
      assert_equal 3, @db.select_value("SELECT count(output) FROM taste_profile_syntheses")
      assert_equal 3, @db.select_value("SELECT count(taste_profile_synthesis_id) FROM taste_profile_revisions")
    end
  end

  private

  def observe
    ObserveTasteProfileRevisions.new.migrate(:up)
  end

  def retire(flag)
    previous = ENV["GLUTTON_PROFILE_RETIREMENT"]
    ENV["GLUTTON_PROFILE_RETIREMENT"] = flag
    @db.transaction(requires_new: true) { RetireTasteProfileProcessingHistory.new.migrate(:up) }
  ensure
    ENV["GLUTTON_PROFILE_RETIREMENT"] = previous
  end

  def with_publications
    @db = ActiveRecord::Base.connection
    path = @db.schema_search_path
    schema = "profile_history_#{Process.pid}"
    @db.create_schema(schema)
    @db.schema_search_path = schema
    @db.execute <<~SQL
      CREATE TABLE taste_profiles(id bigint PRIMARY KEY,user_id bigint);
      CREATE TABLE rating_films(id bigint PRIMARY KEY,user_id bigint,film_id bigint);
      CREATE TABLE ratings(id bigint PRIMARY KEY,rating_film_id bigint,notes text);
      CREATE TABLE taste_profile_inferences(id bigint PRIMARY KEY,taste_profile_id bigint,UNIQUE(taste_profile_id,id));
      CREATE TABLE taste_profile_syntheses(id bigint PRIMARY KEY,taste_profile_id bigint,input jsonb,output jsonb,UNIQUE(taste_profile_id,id));
      CREATE TABLE taste_profile_revisions(id bigint PRIMARY KEY,taste_profile_id bigint,taste_profile_synthesis_id bigint NOT NULL UNIQUE,
        profile text,annotations jsonb,notes jsonb,created_at timestamp,updated_at timestamp,
        FOREIGN KEY(taste_profile_id,taste_profile_synthesis_id) REFERENCES taste_profile_syntheses(taste_profile_id,id) ON DELETE CASCADE);
      CREATE TABLE rating_quality_judgments(taste_profile_revision_id bigint REFERENCES taste_profile_revisions);
      CREATE TABLE rating_quality_assessments(taste_profile_revision_id bigint REFERENCES taste_profile_revisions);
      INSERT INTO taste_profiles VALUES (2,1);
      INSERT INTO rating_films VALUES (5,1,3);
      INSERT INTO ratings VALUES (4,5,'Quiet');
      INSERT INTO taste_profile_syntheses
        SELECT id,2,'[]','{"evidence":[{"film_id":3,"rating_id":4,"text":"Quiet","film_title":"Original",
          "source_paragraphs":["Context"]}],"annotations":[]}'::jsonb || publication
        FROM (VALUES (11,'{"profile":"First","synthesis":{}}'::jsonb),(12,'{"profile":"","summary":"","synthesis":null}'),
          (13,'{"profile":"Latest","summary":"Preview","synthesis":{}}')) AS examples(id,publication);
      INSERT INTO taste_profile_revisions
        SELECT id+20,2,id,output->>'profile','[]','[{"film_id":3,"text":"Quiet"}]',now(),now() FROM taste_profile_syntheses;
    SQL
    ActiveRecord::Migration.suppress_messages { yield }
  ensure
    @db.schema_search_path = path
    @db.drop_schema(schema, if_exists: true)
    @db.schema_cache.clear!
  end
end
