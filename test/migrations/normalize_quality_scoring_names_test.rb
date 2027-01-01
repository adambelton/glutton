require "test_helper"
require Rails.root.join("db/migrate/20261231160000_normalize_quality_scoring_names")

class NormalizeQualityScoringNamesTest < ActiveSupport::TestCase
  test "renames preserve probability keys, values, links and job history including a pending retry" do
    with_previous_names do
      run_migration
      assert_equal [ [ 51, '{"42": 0.1234567890123456789}' ] ], rows("SELECT id, probabilities::text FROM film_quality_judgments")
      assert_equal [ [ 52, '{"notes_4_quality_42_reinforces": 0.81}' ] ], rows("SELECT id, probabilities::text FROM rating_quality_judgments")
      assert_equal [ [ 52 ] ], rows("SELECT journal_judgment_id FROM assessments a JOIN rating_quality_judgments j ON a.journal_judgment_id=j.id")
      assert_equal [ [ 9, 7 ] ], rows("SELECT user_id,taste_profile_revision_id FROM rating_quality_scoring_requests")
      assert_equal [ [ "Ratings::ScoreRatingQualitiesJob", "ratings", "ratings-scoring:4", "[4]", 1, true ] ],
        rows(<<~SQL)
          SELECT job_class,queue_name,labels[1],(serialized_params->'arguments')::text,executions_count,
            scheduled_at='2027-01-02' AND concurrency_key=job_class AND serialized_params->>'job_class'=job_class
            AND serialized_params->>'queue_name'=queue_name FROM good_jobs WHERE finished_at IS NULL
        SQL
      assert_equal [ [ "Ratings::AssessRatingQualitiesJob", "ratings_assessment" ] ],
        rows("SELECT job_class,queue_name FROM good_jobs WHERE finished_at IS NOT NULL")
      assert_equal [ [ "Ratings::AssessRatingQualitiesJob" ] ], rows("SELECT job_class FROM good_job_executions")
      assert_equal [ [ "rating_quality_judgments_id_seq" ], [ "rating_quality_scoring_requests_id_seq" ] ],
        rows("SELECT relname FROM pg_class WHERE relnamespace=current_schema()::regnamespace AND relname LIKE 'rating%_id_seq' ORDER BY 1")
    end
  end

  test "unexpected pending work stops the entire cutover" do
    with_previous_names do
      @db.execute("UPDATE good_jobs SET labels=NULL WHERE finished_at IS NULL")
      assert_raises(ActiveRecord::MigrationError) { run_migration }
      assert_equal [ [ 52 ] ], rows("SELECT id FROM rating_evidence_judgments")
      assert_equal [ [ 51 ] ], rows("SELECT id FROM film_quality_judgments WHERE support IS NOT NULL")
    end
  end

  private

  def run_migration
    @db.transaction(requires_new: true) { NormalizeQualityScoringNames.new.migrate(:up) }
  end

  def rows(sql)
    @db.select_rows(sql)
  end

  def with_previous_names
    @db = ActiveRecord::Base.connection
    path = @db.schema_search_path
    schema = "quality_names_#{Process.pid}"
    @db.create_schema(schema)
    @db.schema_search_path = schema
    @db.execute <<~SQL
      CREATE TABLE film_quality_judgments(id bigserial PRIMARY KEY, support jsonb);
      CREATE TABLE rating_evidence_judgments(id bigserial PRIMARY KEY, probabilities jsonb);
      CREATE TABLE assessments(journal_judgment_id bigint REFERENCES rating_evidence_judgments);
      CREATE TABLE rating_quality_reassessment_requests(id bigserial PRIMARY KEY,user_id bigint,taste_profile_revision_id bigint);
      CREATE INDEX index_rating_quality_reassessments_on_profile_revision ON rating_quality_reassessment_requests(taste_profile_revision_id);
      INSERT INTO film_quality_judgments VALUES (51,'{"42":0.1234567890123456789}');
      INSERT INTO rating_evidence_judgments VALUES (52,'{"notes_4_quality_42_reinforces":0.81}');
      INSERT INTO assessments VALUES (52);
      INSERT INTO rating_quality_reassessment_requests VALUES (6,9,7);
      CREATE TABLE good_jobs(id bigint PRIMARY KEY,job_class text,queue_name text,serialized_params jsonb,labels text[],
        concurrency_key text,scheduled_at timestamp,executions_count int,finished_at timestamp,locked_at timestamp,locked_by_id uuid);
      INSERT INTO good_jobs
        SELECT id,'Ratings::AssessRatingQualitiesJob','ratings_assessment',
          '{"job_class":"Ratings::AssessRatingQualitiesJob","queue_name":"ratings_assessment","arguments":[4]}',
          ARRAY['ratings-assessment:4'],'Ratings::AssessRatingQualitiesJob','2027-01-02',1,CASE WHEN id=1 THEN now() END
        FROM generate_series(1,2) id;
      CREATE TABLE good_job_executions AS SELECT job_class FROM good_jobs WHERE id=2;
    SQL
    ActiveRecord::Migration.suppress_messages { yield }
  ensure
    @db.schema_search_path = path
    @db.drop_schema(schema, if_exists: true)
    @db.schema_cache.clear!
  end
end
