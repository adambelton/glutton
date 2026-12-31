require "test_helper"
require Rails.root.join("db/migrate/20261021190000_create_ratings")
require Rails.root.join("db/migrate/20261107110000_create_rating_qualities")
require Rails.root.join("db/migrate/20261107120000_create_rating_quality_evals")
require Rails.root.join("db/migrate/20261204123000_add_score_source_to_rating_qualities")
require Rails.root.join("db/migrate/20261231120000_observe_rating_quality_sets")
require Rails.root.join("db/migrate/20261231130000_retire_rating_processing_history")

class ObserveRatingQualitySetsTest < ActiveSupport::TestCase
  test "automatic production preparation stops before either incompatible change" do
    original = Rails.env
    cutover = ENV.delete("GLUTTON_RATINGS_CUTOVER")
    retirement = ENV.delete("GLUTTON_RATINGS_RETIREMENT")
    Rails.env = "production"
    assert_raises(ActiveRecord::MigrationError) { ObserveRatingQualitySets.new.up }
    assert_raises(ActiveRecord::MigrationError) { RetireRatingProcessingHistory.new.up }
  ensure
    Rails.env = original
    ENV["GLUTTON_RATINGS_CUTOVER"] = cutover
    ENV["GLUTTON_RATINGS_RETIREMENT"] = retirement
  end

  test "unknown decisions and unapplied rows block observation without changing sources" do
    with_history do
      @db.execute("UPDATE rating_quality_assessments SET output=jsonb_set(output,'{decisions,0,determination}','42') WHERE id=21")
      assert_raises(ActiveRecord::MigrationError) { ObserveRatingQualitySets.new.migrate(:up) }
      @db.execute("DELETE FROM rating_qualities WHERE rating_quality_assessment_id=21")
      assert_raises(ActiveRecord::MigrationError) { ObserveRatingQualitySets.new.migrate(:up) }
      assert_equal "rating_journal", @db.select_value("SELECT score_source FROM rating_qualities WHERE id=91")
    end
  end

  test "repeat observation and separate retirement preserve ordered equal groups and correct both source formats" do
    with_history do
      observation = ObserveRatingQualitySets.new
      observation.migrate(:up)
      observed = rows("SELECT * FROM rating_quality_sets ORDER BY id")
      observation.observe_baseline
      assert_equal observed, rows("SELECT * FROM rating_quality_sets ORDER BY id")
      assert_equal [ [ 21 ], [ 22 ], [ nil ] ], rows("SELECT current_rating_quality_set_id FROM ratings ORDER BY id")
      assert_equal 3, rows("SELECT id FROM rating_quality_assessments").size
      retirement = RetireRatingProcessingHistory.new
      assert_raises(ActiveRecord::MigrationError) { retirement.migrate(:up) }
      ENV["GLUTTON_RATINGS_RETIREMENT"] = "20261231130000"
      @db.execute("UPDATE ratings SET current_rating_quality_set_id=20 WHERE id=1")
      assert_raises(ActiveRecord::MigrationError) { retirement.migrate(:up) }
      @db.execute("UPDATE ratings SET current_rating_quality_set_id=21 WHERE id=1")
      retirement.migrate(:up)
      assert_empty rows("SELECT id FROM rating_quality_assessments")
      assert_empty rows("SELECT id FROM rating_evidence_judgments")
      assert_equal observed, rows("SELECT * FROM rating_quality_sets ORDER BY id")
      assert_equal 23, @db.select_value("SELECT nextval('rating_quality_sets_id_seq')")
      assert_equal [ [ 91, 20, 1, 4, "glutton_profile" ], [ 92, 21, 1, 4, "glutton_profile" ],
        [ 93, 22, 1, 0, "rating_journal" ] ], rows(<<~SQL)
        SELECT q.id,s.id,q.quality_id,q.score,q.score_source FROM rating_qualities q
        JOIN rating_quality_sets s ON s.id=q.rating_quality_set_id
        WHERE q.created_at='2026-11-30' AND q.updated_at='2026-12-01'
          AND s.comparison_at='2026-11-29' AND s.baseline_observed_at IS NOT NULL ORDER BY q.id
      SQL
    end
  end

  test "private controls preserve pending work across both gates and detect changed targets, markers and job payloads" do
    with_history do
      @db.execute <<~SQL
        CREATE TABLE users (id bigint);
        CREATE TABLE taste_profiles (id bigint, user_id bigint);
        ALTER TABLE taste_profile_revisions ADD COLUMN taste_profile_id bigint;
        CREATE TABLE rating_quality_reassessment_requests (id bigint, user_id bigint, taste_profile_revision_id bigint);
        CREATE TABLE taste_profile_refresh_requests
          (id bigint, user_id bigint, generation uuid, processing_generation uuid, processing_job_id uuid);
        CREATE TABLE good_jobs (id uuid, job_class text, serialized_params jsonb, scheduled_at timestamp, finished_at timestamp);
        CREATE TABLE good_job_executions (id uuid, finished_at timestamp);
        INSERT INTO users VALUES (1);
        INSERT INTO taste_profiles VALUES (2,1);
        INSERT INTO taste_profile_revisions VALUES (3,2),(4,2);
        INSERT INTO rating_quality_reassessment_requests VALUES (5,1,4);
        INSERT INTO good_jobs VALUES
          (gen_random_uuid(),'Ratings::ReassessRatingQualitiesJob','{"arguments":[1,4]}',now(),NULL),
          (gen_random_uuid(),'Ratings::RefreshTasteProfileJob','{"arguments":[1,{"manual":false}]}',now(),NULL);
        INSERT INTO taste_profile_refresh_requests
          SELECT 6,1,generation,generation,id FROM good_jobs CROSS JOIN (SELECT gen_random_uuid() generation) g
          WHERE job_class='Ratings::RefreshTasteProfileJob';
      SQL
      controls("baseline")
      assert_equal [ [ 2, 1 ] ], rows("SELECT count(pending_job),count(processing_job) FROM before_pending")
      ObserveRatingQualitySets.new.migrate(:up)
      assert_equal [ 0 ], controls("verify").values.uniq
      ENV["GLUTTON_RATINGS_RETIREMENT"] = "20261231130000"
      RetireRatingProcessingHistory.new.migrate(:up)
      assert_equal [ 0 ], controls("verify").values.uniq

      @db.execute <<~SQL
        UPDATE rating_quality_reassessment_requests SET taste_profile_revision_id=3;
        UPDATE taste_profile_refresh_requests SET processing_generation=NULL;
        UPDATE good_jobs SET serialized_params='{"arguments":[1,3]}',scheduled_at=now()+interval '1 day'
          WHERE job_class='Ratings::ReassessRatingQualitiesJob';
      SQL
      changes = controls("verify")
      %w[request_differences refresh_differences job_differences pending_work_differences].each do |name|
        assert_operator changes.fetch(name), :>, 0
      end
    end
  end

  private

  def controls(name)
    sql = Rails.root.join("script/ratings_cutover/#{name}.psql").read.lines.reject { |line| line.start_with?("\\") }.join
    sql.split(/;\s*$/).each_with_object({}) do |statement, differences|
      next if statement.blank?

      result = @db.execute(statement)
      differences.merge!(result.first.slice(*result.fields.grep(/_differences$/))) if result.ntuples.positive?
    end
  end

  def rows(sql)
    @db.select_rows(sql)
  end

  def with_history
    retirement = ENV.delete("GLUTTON_RATINGS_RETIREMENT")
    @db = ActiveRecord::Base.connection
    path = @db.schema_search_path
    schema = "ratings_cutover_#{Process.pid}"
    @db.create_schema(schema)
    @db.schema_search_path = schema
    ActiveRecord::Migration.suppress_messages do
      %w[rating_films qualities film_quality_sets taste_profile_revisions].each do |table|
        @db.create_table(table)
      end
      [ CreateRatings, CreateRatingQualities, CreateRatingQualityEvals, AddScoreSourceToRatingQualities ].each do |migration|
        migration.new.migrate(:up)
      end
      @db.execute <<~SQL
        ALTER TABLE rating_quality_evals RENAME TO rating_quality_assessments;
        ALTER TABLE rating_qualities RENAME COLUMN rating_quality_eval_id TO rating_quality_assessment_id;
        INSERT INTO rating_films(id) VALUES (1);
        INSERT INTO qualities(id) VALUES (1);
        INSERT INTO ratings(id,rating_film_id,value,created_at,updated_at)
          SELECT i,1,'brilliant',now(),now() FROM generate_series(1,3) i;
        INSERT INTO rating_quality_assessments(id,rating_id,output,created_at,updated_at)
          SELECT id, rating, '{"notes":{},"calls":[],"qualities":{"1":{}}}'::jsonb || details::jsonb,'2026-11-29',now()
          FROM (VALUES
            (20,1,'{"decisions":[{"quality_id":1,"applicable":false}],"implicit_assessment":{"applicable_quality_ids":[1]}}'),
            (21,1,'{"decisions":[{"quality_id":1,"determination":null}],"implicit_assessment":{"determinations":{"1":"reinforces"}}}'),
            (22,2,'{"decisions":[{"quality_id":1,"determination":"criticises_execution"}]}')
          ) AS history(id,rating,details);
        INSERT INTO rating_qualities(id,rating_id,rating_quality_assessment_id,quality_id,classification,score,score_source,created_at,updated_at)
          SELECT id, rating, origin, 1,'implicitly_expressed',score,source,'2026-11-30','2026-12-01'
          FROM (VALUES (91,1,20,4,'rating_journal'),(92,1,21,4,'rating'),(93,2,22,0,'glutton_profile')) AS scores(id,rating,origin,score,source);
      SQL
      yield
    end
  ensure
    ENV["GLUTTON_RATINGS_RETIREMENT"] = retirement
    @db.schema_search_path = path
    @db.drop_schema(schema, if_exists: true)
    @db.schema_cache.clear!
  end
end
