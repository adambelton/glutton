# Registry attribution cutover

**Proposed controls for review.** Follow the [coordinated incompatible release convention](../development.md#coordinated-incompatible-releases). No release is authorised. Old writers omit set IDs and old readers would include superseded links. Old assignment jobs carry a different keyword.

## Outstanding approval gates

- Both Render services track main with `checksPass` and run `db:prepare`. Verify **both** automatic deployment holds before merge. Rehearse maintenance, private isolation, producer shutdown, actual web and worker retirement, prevention of reconnects and exact-SHA startup. Demonstrate how normal queues and schedules stay gated while the target worker is tested. The December web pre-deploy path alone cannot meet these conditions.
- Identify a working target-build migration executor that remains available with both application processes stopped, including direct PostgreSQL access and verified role grants. The [observation guard](../../db/migrate/20261228120000_version_registry_film_qualities.rb) rejects preparation before DDL without process-local opt-in. The [retirement guard](../../db/migrate/20261230120000_retire_registry_processing_history.rb) requires its own approval and process-local value. Never configure either on a service or run both steps with a single preparation command.
- Verify live catalogue, grants and pending work below. Time a comparable hosted rehearsal and full database restore. The provisional window remains unapproved. Missing evidence blocks release.

## PostgreSQL inventory

Verified on a local PostgreSQL 17.9 catalogue at migration 20261217140000. Render reports major 17. The connector could not inspect production SQL through its IP allowlist. Recheck the database, schema, jobs, privileges and timings on an authorised connection before approval. Do not widen network access for this procedure.

| Relation | Existing storage and change |
| --- | --- |
| `films` | Bigint PK, unique TMDB ID, Wikidata index and format check, object checks on metadata and Wikipedia. Add an indexed nullable bigint current pointer and FK `(current_film_quality_set_id,id) → film_quality_sets(id,film_id)`. |
| `film_quality_judgments` | New film FK, required model and inference version, JSONB input, support and provenance with shape check, timestamps. Unique `(id,film_id)` and lookup `(film_id,inference_policy_version,id)`. |
| `film_quality_assessments` | Retain film FK, film index and unique `(id,film_id)` to enforce same-film lineage on both sides. Add composite `(film_quality_judgment_id,film_id)` FK, selection version and lookup by judgment/version/id. At retirement remove all unlinked rows, `input` and the historical output constraint. Require judgment, version and selection-only output shape. |
| `film_quality_sets` | New film FK, unique `(id,film_id)`, history `(film_id,id)`, assessment index and same-film composite assessment FK. Unique observed baseline per film. Checked alternatives are observation time alone or assessment, acceptance time and policy. Generated writes require a completed linked assessment. |
| `film_qualities` | Keep ID, quality FK and index and both timestamps. Add required set key. Replace unique film/quality with unique set/quality. The temporary composite set/film FK protects observation. Retirement drops `film_id`, `film_quality_assessment_id` and their dependent indexes and FKs, then installs the simple set FK. |

Every new FK target has a unique key. No private account graph changes. Check runtime privileges for the new tables and sequences and grant the authorised snapshot reader SELECT on sets and judgments through the existing access process. Preserve grants for all existing tables. Check before switching the extractor.

## Reader cutover

| Former source | 4B authority | Review check |
| --- | --- | --- |
| Film and Quality associations returned every link | Film reads through its current set. `FilmQuality.current` restricts reverse reads. History is available through sets. | Check preload, film page, admin detail and quality lists. |
| Initial admission inferred from links | The film must have usable sources and no head. The public result retains film, members and assessment and adds `film_quality_set`. The job and loaders preserve zero-match warnings. | Empty accepted heads still appear in the coverage query but cannot be initially assigned again. |
| Catalogue membership queried all film links | `FilmQualityMembership` selects only current members. Recommendations uses the same IDs, and Ratings still reads ordered `film.qualities`. | Compare candidate matches and definition IDs with the saved baseline. No Ratings storage change. |
| Admin evidence used embedded support | Follow the set to the assessment and its judgment. | Check generated probability and attributed source in rehearsal. All observed members lack evidence after cutover. |
| Snapshot counted all rows and exported linked assessments | One current-members CTE drives counts and referenced evaluations. | Match films, qualities, categories and link identities exactly. Baseline evaluation IDs and support become null. |

## Sizing and hold points

The 1 December private production manifest counted 4,832 films and 98,293 links. The revised two-step rehearsal restored the schema and catalogue from a pre-4B local backup on isolated PostgreSQL 17.9. It included 4,834 films, 235 qualities, nine categories, 98,301 links and 4,836 legacy assessments. Rails reported 1.68 seconds for observation and 2.03 seconds for retirement. Both steps use a five-second lock timeout and hold exclusive locks through commit. These local timings exclude full restore, hosted lock waits and comparison time.

All ten business checks below were empty at each gate. The three legacy comparisons also passed before retirement. There were 4,824 observed heads, ten films without links and zero judgments. Retirement left zero assessments. Read-only SQLite format 1 imports matched films, categories, qualities and every link ID and film/quality pair in both directions. Referenced evaluations fell from 4,824 to zero. No inference or reconciliation ran. The [migration test](../../test/migrations/version_registry_film_qualities_test.rb) separately covers mixed, manual, failed, unapplied, missing and repeat observation cases, disabled retirement and a broken pointer.

Allow **30 minutes provisionally**, with preparation, target build, restore rehearsal and CI complete before the hold. Recent five Render deploys took roughly 1–4 minutes for web and 0.5–3 minutes for worker. These include build time and do not measure a coordinated outage. Budget five minutes for drain and baseline, two for migration, five for checks, ten for coordinated boots and eight for decisions and contingency. Verify on a comparable restored host with current volumes before approval. Agree a separate recovery time for restoring a backup. If gating, measured migration, restore or service startup cannot fit the agreed limits, stop and review an expand/backfill/cutover/contract sequence with a read-compatible bridge within 4B.

## Assignment job transition

Discovery keeps `registry_assignment` and operators may use the default queue. Both submit one keyword hash with a single `film_id:` per execution. The old `film_ids:` array cannot run on the new worker. Inspect all queues at authorised preflight and again after the drain. Include future schedules, interrupted executions, outstanding retries and retained failures eligible for manual retry. Record job IDs and argument shapes privately, never argument values or raw errors in logs.

```sql
SELECT j.id, j.queue_name, j.scheduled_at, j.performed_at, j.finished_at,
       j.locked_at, j.error_event, j.executions_count, j.error IS NOT NULL AS has_error,
       jsonb_typeof(j.serialized_params->'arguments') AS arguments,
       jsonb_typeof(j.serialized_params #> '{arguments,0,film_ids}') AS old_batch,
       jsonb_typeof(j.serialized_params #> '{arguments,0,film_id}') AS single_film,
       e.error_event AS execution_event, e.finished_at AS execution_finished
FROM good_jobs j LEFT JOIN good_job_executions e ON e.active_job_id = j.active_job_id
WHERE j.job_class = 'Registry::AssignInitialFilmQualitiesJob'
  AND (j.finished_at IS NULL OR j.error IS NOT NULL OR e.error_event IS NOT NULL)
ORDER BY j.id, e.created_at;
```

Stop admission first. Let already authorised old work finish on the old build at its due time. Check the legacy per-film warnings and accepted state because a completed batch can contain failures. Preserve job IDs, schedules, retry metadata and execution history. Do not retry a completed batch on the new build. Review interruptions, partial outcomes and uncertain dispatches individually with the owner. Require zero runnable or outstanding old payloads and an explicit disposition for retained failures. Unknown shapes or work that cannot drain in time block cutover pending a separately reviewed transition. Never silently discard, split, resubmit, expedite or globally retry work.

## Preflight and baseline

Verify the target database and role, current schema, grants, index definitions and actual counts before applying the shared hold. Repeat after isolation.

```sql
SELECT current_database(), current_setting('server_version'), max(version) FROM schema_migrations;
SELECT relname, n_live_tup, pg_total_relation_size(relid) FROM pg_stat_user_tables
WHERE relname IN ('films','film_qualities','film_quality_assessments','qualities','quality_categories');
SELECT conrelid::regclass, conname, convalidated, pg_get_constraintdef(oid)
FROM pg_constraint WHERE conrelid::regclass::text IN
 ('films','film_qualities','film_quality_assessments','film_quality_judgments','film_quality_sets');
SELECT tablename, indexdef FROM pg_indexes WHERE schemaname = 'public'
AND tablename IN ('films','film_qualities','film_quality_assessments','film_quality_judgments','film_quality_sets');
SELECT c.relname, pg_get_userbyid(c.relowner) AS owner, c.relacl,
       has_table_privilege(current_user, c.oid, 'SELECT') AS can_read,
       has_table_privilege(current_user, c.oid, 'INSERT') AS can_insert,
       has_table_privilege(current_user, c.oid, 'UPDATE') AS can_update
FROM pg_class c WHERE c.relnamespace = 'public'::regnamespace AND c.relname IN
 ('films','film_qualities','film_quality_assessments','film_quality_judgments','film_quality_sets',
  'qualities','quality_categories');
SELECT current_user, has_schema_privilege(current_user, 'public', 'CREATE') AS can_create;
```

Check owner or role membership for ALTER and DELETE, sequence rights and runtime and snapshot grants separately. Take and verify a recoverable full backup after draining all writers. Save the pre-cutover read-only snapshot with the deployed extractor. Capture controls in a dedicated direct verification session, in **temporary tables only**. Commit each statement and leave no open transaction during DDL. Keep the session isolated and connected, with a recoverable baseline on the restored copy. If the connection is lost, recover the controls from that copy before proceeding. Use a private location outside the checkout for any exports. Compare count and identity of manual and mixed groups and record failed and completed proposal totals. Keep source and provider content private.

```sql
CREATE TEMP TABLE before_members AS SELECT * FROM film_qualities;
CREATE TEMP TABLE before_without AS
  SELECT id FROM films WHERE NOT EXISTS (SELECT 1 FROM film_qualities q WHERE q.film_id = films.id);
CREATE TEMP TABLE before_proposals AS
  SELECT id, film_id, created_at, updated_at, md5(input::text) AS i, md5(output::text) AS o
  FROM film_quality_assessments;
SELECT count(*), count(DISTINCT film_id), count(*) FILTER (WHERE film_quality_assessment_id IS NULL)
FROM before_members;
SELECT count(*) FROM before_without;
SELECT output->>'status', count(*) FROM film_quality_assessments GROUP BY 1;
```

## Execution and verification

**Observation.** Require approved downtime, both services stopped, zero incompatible jobs, verified recovery and exactly the two reviewed pending migrations. From the isolated target build on the direct endpoint run only the first command. Keep the hold between steps. Record exit status, migration versions, locks and timings. On an ambiguous result check the actual schema and migration version from another connection before deciding how to proceed.

```sh
GLUTTON_REGISTRY_CUTOVER=20261228120000 RAILS_ENV=production bin/rails db:migrate:up VERSION=20261228120000
```

**Business checks at both gates.** Repeat the inventory on a fresh connection. Require validated constraints, valid indexes, expected privileges, no admitted work and exactly one observed set per previously assigned film. Run this block in the control session after each step. All ten queries must return zero rows. The join deliberately ignores both obsolete member columns.

```sql
CREATE TEMP VIEW visible AS
  SELECT q.id, s.film_id, q.quality_id, q.created_at, q.updated_at
  FROM films f JOIN film_quality_sets s ON s.id = f.current_film_quality_set_id AND s.film_id = f.id
  JOIN film_qualities q ON q.film_quality_set_id = s.id;
CREATE TEMP VIEW after_without AS
  SELECT id FROM films WHERE NOT EXISTS (SELECT FROM visible WHERE film_id = films.id);

SELECT film_id, quality_id FROM before_members EXCEPT ALL SELECT film_id, quality_id FROM visible;
SELECT film_id, quality_id FROM visible EXCEPT ALL SELECT film_id, quality_id FROM before_members;
SELECT id, film_id, quality_id, created_at, updated_at FROM before_members EXCEPT ALL TABLE visible;
TABLE visible EXCEPT ALL SELECT id, film_id, quality_id, created_at, updated_at FROM before_members;
TABLE before_without EXCEPT ALL TABLE after_without;
TABLE after_without EXCEPT ALL TABLE before_without;
SELECT film_id, quality_id FROM visible GROUP BY 1,2 HAVING count(*) <> 1;
SELECT s.id FROM film_quality_sets s LEFT JOIN films f
  ON f.id = s.film_id AND f.current_film_quality_set_id = s.id
WHERE f.id IS NULL OR s.baseline_observed_at IS NULL OR s.accepted_at IS NOT NULL
   OR s.film_quality_assessment_id IS NOT NULL OR s.acceptance_policy_version IS NOT NULL
   OR NOT EXISTS (SELECT FROM film_qualities q WHERE q.film_quality_set_id = s.id);
SELECT id FROM film_qualities EXCEPT ALL SELECT id FROM visible;
SELECT id FROM film_quality_judgments;
DROP VIEW after_without, visible;
```

**Before retirement only.** Verify every original proposal and member origin is still in place. All three queries must return zero rows. Require the exact saved assessment total, zero judgments and only the retirement version pending. Stop on any discrepancy.

```sql
SELECT * FROM before_proposals EXCEPT ALL
SELECT id, film_id, created_at, updated_at, md5(input::text), md5(output::text) FROM film_quality_assessments;
SELECT id, film_id, created_at, updated_at, md5(input::text), md5(output::text) FROM film_quality_assessments
EXCEPT ALL TABLE before_proposals;
SELECT b.id FROM before_members b JOIN film_qualities q ON q.id = b.id
WHERE b.film_quality_assessment_id IS DISTINCT FROM q.film_quality_assessment_id;
```

**Destructive retirement.** Record the comparisons, confirm the tested restore point is accessible and obtain explicit authorisation for loss of legacy Registry evidence. Keep services and all writers isolated. Run only the second command. It refuses new judgments, empty or non-current observations and mismatched heads. It removes obsolete Registry processing including failed and unapplied rows. Leave Foundation, GoodJob, Ratings, Profile and operational history alone.

```sh
GLUTTON_REGISTRY_RETIREMENT=20261230120000 RAILS_ENV=production bin/rails db:migrate:up VERSION=20261230120000
```

Repeat the business checks above. Verify both versions recorded, no pending migrations, the final columns and constraints in the inventory, and zero rows in assessments and judgments. Compare [snapshot](../../script/film_knowledge/README.md) identities under the intended reader role. Verify the expected loss of exported processing evidence. Check signed-in filters, film pages, baseline evidence, coverage, Ratings definition order and recommendation inputs before resuming. Test generated evidence and the serialised single-film job only in isolated rehearsal with stubbed transport.

Start the same reviewed SHA on web and worker under the shared hold. Verify live revisions, health endpoint, catalogue reads and a completed safe non-inference job. Recheck queue shapes and logs before restoring admission, schedules and deployment settings. Close the temporary control session and dispose of private exports under the retention policy.

## Recovery constraints

Follow [shared recovery](../development.md#coordinated-incompatible-releases). Neither migration has a destructive down path. If either transaction fails, verify rollback and keep the hold. After observation the old writer is unsafe. After retirement even old reads can fail. Prefer forward repair. Recover lost evidence only from a tested full pre-window backup with matching clients, job contracts and deletion replay. After new writes, require schema-aware recovery or an explicit owner decision on intervening data. Never recreate lost history by inference.
