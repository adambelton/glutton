# Registry attribution cutover

**Proposed procedure for maintainer review. No production change authorised.** This is a coordinated, incompatible release. Keep the PR unmerged until the owner approves the window, fallback, automatic deployment hold and named operator. The [4A design](../ai_artefact_cutover_design.md#migration-and-release-sequence) and [general recovery rules](../development.md#production-schema-changes) apply.

## Why both services must be held

The Glutton workspace has `glutton-production-web` and `glutton-production-worker` on main with `checksPass` automatic deployments. Both run `bin/rails db:prepare`, web before deploy and worker before `exec bundle exec good_job start`. Neither can provide the migration window while its predecessor still runs. Old writers omit set IDs. Old readers would include historical links. A new worker starts consuming immediately unless explicitly gated.

**Before merge**, arrange and verify a hold on automatic deployment for both services, freeze unrelated releases and confirm no pending builds, hooks or one-offs can deploy. Keep main CI required. The [migration](../../db/migrate/20261228120000_version_registry_film_qualities.rb) also stops production preparation before DDL unless the single executor has a process-local opt-in. Never save that setting on a service. The check alone cannot prevent a mixed release or failed startup. If either hold cannot be demonstrated, defer merge.

## PostgreSQL inventory

Verified on a local PostgreSQL 17.9 catalogue at migration 20261217140000. Render reports major 17. The connector could not inspect production SQL through its IP allowlist. Recheck the database, schema, jobs, privileges and timings on an authorised connection before approval. Do not widen network access for this procedure.

| Relation | Existing storage and change |
| --- | --- |
| `films` | Bigint PK, unique TMDB ID, Wikidata index and format check, object checks on metadata and Wikipedia. Add an indexed nullable bigint current pointer and FK `(current_film_quality_set_id,id) → film_quality_sets(id,film_id)`. |
| `film_quality_judgments` | New film FK, required model and inference version, JSONB input, support and provenance with shape check, timestamps. Unique `(id,film_id)` and lookup `(film_id,inference_policy_version,id)`. |
| `film_quality_assessments` | Keep film FK, film index, unique `(id,film_id)`, input array and original output rule for unlinked rows. Add nullable `(film_quality_judgment_id,film_id)` FK to judgment `(id,film_id)`, selection version and candidate index on judgment/version/id. Linked branch requires a completed selection with empty input array. |
| `film_quality_sets` | New film FK, unique `(id,film_id)`, history `(film_id,id)`, assessment index and same-film composite assessment FK. Unique observed baseline per film. Checked alternatives are observation time alone or assessment, acceptance time and policy. Generated writes require a completed linked assessment. |
| `film_qualities` | Keep film, quality and optional same-film assessment FKs and indexes. Add required `(film_quality_set_id,film_id)` FK to set `(id,film_id)`. Replace unique film/quality with unique set/quality after population and validation. All catalogue FKs retain restrictive deletion. |

Every new FK target has a unique key. No private account graph changes. Check runtime privileges for the new tables and sequences and grant the authorised snapshot reader SELECT on judgments through the existing access process. Preserve grants for all existing tables. Check before switching the extractor.

## Reader cutover

| Former source | 4B authority | Review check |
| --- | --- | --- |
| Film and Quality associations returned every link | `FilmQuality.current` limits both directions to the pointer. History is reached through sets or individual assessment links. | Check preload, film page, admin detail, quality lists and historical manual origins. |
| Initial admission inferred from links | The film must have usable sources and no head. The public result retains film, members and assessment and adds `film_quality_set`. The job and loaders preserve zero-match warnings. | Empty accepted heads still appear in the coverage query but cannot be initially assigned again. |
| Catalogue membership queried all film links | `FilmQualityMembership` selects only current members. Recommendations uses the same IDs, and Ratings still reads ordered `film.qualities`. | Compare candidate matches and definition IDs with the saved baseline. No Ratings storage change. |
| Admin evidence used embedded support | Follow the original member assessment. Its support reader follows a linked judgment or reads legacy JSON. Unlinked members have no assessment. | Check saved source, probability and any old paragraph references under existing authorisation. |
| Snapshot counted all rows and exported linked assessments | One current-members CTE drives every aggregate and evaluation inclusion. Linked judgments provide policy, model and support. | Compare format 1 rows with the old extract, excluding extraction time, database identity and migration metadata. |

## Sizing and hold points

The 1 December private production manifest counted 4,832 films and 98,293 links. The isolated local catalogue rehearsal used 4,834 films, 4,836 assessments, 235 qualities and 98,301 links. The migration transaction including commit took 3.49 seconds. It held ACCESS EXCLUSIVE on films, assessments and members through commit. The local development application took 3.54 seconds. Restoring the schema and catalogue portion of its backup took 17.05 seconds. Running the single-version Rails command there took 2.54 seconds of migration time and the verification SQL below returned no differences. This restore excludes private user data and does not time whole-system recovery. The migration uses a five-second lock timeout. A stalled or larger database can take longer. The 4,824 observed heads, ten films without members and zero judgments matched expectation. Repeating observation preserved every head. Both directions of the membership, identity, assessment and absence comparisons returned zero differences. SQLite format 1 imports before and after matched across films, links, evaluations, categories and qualities. The [migration test](../../test/migrations/version_registry_film_qualities_test.rb) separately covers mixed, manual, failed, empty and never-assessed fixtures.

Allow **30 minutes provisionally**, with preparation, target build, restore rehearsal and CI complete before the hold. Recent five Render deploys took roughly 1–4 minutes for web and 0.5–3 minutes for worker. These include build time and do not measure a coordinated outage. Budget five minutes for drain and baseline, two for migration, five for checks, ten for coordinated boots and eight for decisions and contingency. Verify on a comparable restored host with current volumes before approval. Agree a separate recovery time for restoring a backup. If gating, measured migration, restore or service startup cannot fit the agreed limits, stop and review an expand/backfill/cutover/contract sequence with a read-compatible bridge within 4B.

## Preflight and baseline

1. Confirm the merge SHA passed **Repository checks**, the exact old web and worker SHAs, the target build, and the Glutton production database identity and region. Prepare private target boot, queue isolation and an old-build fallback on the restored pre-cutover schema. Do not let a resumed service boot an old build against changed storage. Confirm point-in-time recovery or an equivalent consistent backup with a tested restore, deletion replay access and a recorded recovery point. Include jobs and the whole application database.
2. Gate public, private, operator and bypass requests. Stop imports, schedulers, consoles and producers. Pause queue consumption, drain in-flight work gracefully and shut down outgoing workers and web processes. Verify there is no reconnect path, no active executions, no unexpected sessions, blocking locks or prepared transactions. Check `pg_stat_activity`, `pg_locks` and `pg_prepared_xacts` without dumping query text. A forced exit or unknown provider outcome requires review before retry.
3. Run read-only inventory against the actual target. Verify constraints and indexes against the table above. Record sizes and counts, latest migration and pending/retrying jobs by queue, class and shape only. Confirm `Registry::AssignInitialFilmQualitiesJob` still receives one keyword hash with an array of film IDs, on the import queue or the existing operator queue. Keep scheduled times, retry state and IDs. Do not globally retry, enqueue or discard jobs. Stop on unknown payloads.

```sql
SELECT current_database(), current_setting('server_version'), max(version) FROM schema_migrations;
SELECT relname, n_live_tup, pg_total_relation_size(relid) FROM pg_stat_user_tables
WHERE relname IN ('films','film_qualities','film_quality_assessments','qualities','quality_categories');
SELECT conrelid::regclass, conname, convalidated, pg_get_constraintdef(oid)
FROM pg_constraint WHERE conrelid::regclass::text IN
 ('films','film_qualities','film_quality_assessments','film_quality_judgments','film_quality_sets');
SELECT tablename, indexdef FROM pg_indexes WHERE schemaname = 'public'
AND tablename IN ('films','film_qualities','film_quality_assessments','film_quality_judgments','film_quality_sets');
SELECT queue_name, job_class, jsonb_typeof(serialized_params->'arguments') AS arguments,
       jsonb_typeof(serialized_params #> '{arguments,0,film_ids}') AS film_ids,
       count(*), count(*) FILTER (WHERE error IS NOT NULL) AS with_error
FROM good_jobs WHERE finished_at IS NULL GROUP BY 1,2,3,4;
```

4. Capture controls in a dedicated direct verification session, in **temporary tables only**. Commit each statement and leave no open transaction during DDL. Keep the session isolated and connected, with a recoverable baseline on the restored copy. If the connection is lost, recover the controls from that copy before proceeding. Use a private location outside the checkout for any exports. Compare count and identity of manual and mixed groups and record failed and completed proposal totals. Keep source and provider content private.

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

1. Only after separate approval, run **one** isolated target process on the direct endpoint with the reviewed migration role. Verify this is the sole pending migration. Use `GLUTTON_REGISTRY_CUTOVER=20261228120000 RAILS_ENV=production bin/rails db:migrate:up VERSION=20261228120000` once. Record times, outcome and blocking. Keep both services stopped. An ambiguous exit requires a fresh connection to check migration version, locks and actual schema before any decision.
2. From a fresh direct connection repeat the catalogue inventory, check all FKs validated, all new indexes valid and migration 20261228120000 recorded. In the control session compare **both directions** before allowing new writes. Every difference or anomaly query below must be empty. Also confirm set count equals preflight distinct assigned films and no judgments, generated sets or newly admitted jobs appeared.

```sql
CREATE TEMP VIEW visible AS SELECT q.* FROM film_qualities q JOIN films f
  ON f.id=q.film_id AND f.current_film_quality_set_id=q.film_quality_set_id;
CREATE TEMP VIEW after_without AS
  SELECT id FROM films WHERE NOT EXISTS (SELECT 1 FROM visible q WHERE q.film_id=films.id);
CREATE TEMP VIEW after_proposals AS
  SELECT id, film_id, created_at, updated_at, md5(input::text) AS i, md5(output::text) AS o
  FROM film_quality_assessments;

SELECT film_id,quality_id,film_quality_assessment_id FROM before_members
EXCEPT ALL SELECT film_id,quality_id,film_quality_assessment_id FROM visible;
SELECT film_id,quality_id,film_quality_assessment_id FROM visible
EXCEPT ALL SELECT film_id,quality_id,film_quality_assessment_id FROM before_members;
SELECT * FROM before_members EXCEPT ALL
SELECT id,film_id,quality_id,film_quality_assessment_id,created_at,updated_at FROM visible;
SELECT id,film_id,quality_id,film_quality_assessment_id,created_at,updated_at FROM visible
EXCEPT ALL SELECT * FROM before_members;
TABLE before_without EXCEPT ALL TABLE after_without;
TABLE after_without EXCEPT ALL TABLE before_without;
TABLE before_proposals EXCEPT ALL TABLE after_proposals;
TABLE after_proposals EXCEPT ALL TABLE before_proposals;

SELECT film_id,quality_id FROM visible GROUP BY 1,2 HAVING count(*) <> 1;
SELECT s.id FROM film_quality_sets s LEFT JOIN films f
  ON f.id=s.film_id AND f.current_film_quality_set_id=s.id
WHERE f.id IS NULL OR s.baseline_observed_at IS NULL
   OR NOT EXISTS (SELECT 1 FROM visible v WHERE v.film_quality_set_id=s.id);
SELECT id FROM film_qualities EXCEPT ALL SELECT id FROM visible;
SELECT id FROM film_quality_judgments;
```

3. Boot only the matching web SHA privately. Verify `/up`, signed-in catalogue and film page, manual and generated evidence where available, coverage, Ratings definition ordering and recommendation inputs. Confirm the [snapshot](../../script/film_knowledge/README.md) passes under the intended read role. Use the existing job with synthetic transport on the isolated rehearsal only.
4. Start the matching worker with normal queues and schedulers still held. Check its preparation has no pending DDL. Verify both SHAs, old process retirement and a completed safe non-inference job in isolation. If isolation cannot be demonstrated, do not start the worker or proceed. Review errors, queue backlog, traces and catalogue counts before restoring consumers, producers and traffic in order. Restore CI-gated automatic deploys only after explicit release sign-off and an empty pending release list. No reconciliation or inference smoke run.

## Recovery

Before commit, let PostgreSQL roll back and verify the original version, uniqueness, controls and both old builds before reopening. After commit, keep the hold and prefer a compatible forward repair. The migration has no destructive down path. An application rollback alone cannot write the new schema. If the owner elects restore, isolate both services and all clients, preserve the failed database for investigation and restore the verified pre-window backup to a separate target. Validate controls, old grants and old job compatibility. Replay account deletions, reconcile external effects, pending jobs and any intervening writes explicitly before routing the matching fallback pair. Once new history exists, an old projection can lose accepted and unaccepted work. Require a schema-aware recovery or an explicit data recovery decision. Never infer a safe retry from a timeout.
