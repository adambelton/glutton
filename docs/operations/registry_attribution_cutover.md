# Registry attribution cutover

## Production outcome

On 30 December 2026 both production services deployed `51285d03c8d44a1994fb30f3044babf549828006`. The procedure below records the one-time release. Do not rerun it or start the previous build against the migrated database.

| Stage (UTC) | Verified result |
| --- | --- |
| Inactivity | Honeycomb and Render logs agreed for 14:10:15–14:25:15 and 14:10:30–14:25:30. The last unclassified request at 14:09:58 was treated as activity. After excluding health checks, background work and a known operator request, both intervals had zero user requests. |
| Isolation | Both automatic deployments were off before maintenance began at 14:26:57. By 14:32:41 the previous processes had exited and no outstanding work or competing writers remained. The full export completed and point-in-time recovery covered the drained database. |
| Observation `20261228120000` | 14:56:42–14:56:54. The held worker ran the migration after main CI passed. All 13 comparisons returned zero rows, including the checks on 4,836 legacy assessments and the original member references. |
| Retirement `20261230120000` | 14:59:12–14:59:21. All ten business checks returned zero rows again. The database had all 62 migration versions, valid constraints and indexes, the required grants and no Registry assessments or judgments. |
| Startup | Web went live at 15:06:30. The restricted worker completed one health job at 15:09:59. The ordinary worker went live at 15:12:21. After the restricted scheduler stopped at 15:14:22, all three ordinary schedules ran successfully at 15:15. |

Of 4,837 films, 4,826 had observed current sets and 11 still had no set. All 98,346 membership IDs, film and quality pairs and timestamps matched before and after retirement. Both catalogue extracts agreed on films, 235 qualities, nine categories and every membership. Referenced assessments fell from 4,826 to zero as intended. The cutover created no inferred evidence.

The cutover took 65 minutes 29 seconds from the first hold at 14:25:59.836 to restoration of the last deployment setting at 15:31:29. The database, both builds and ordinary worker execution passed verification before minute 60. A locked operator desktop delayed reopening. Public maintenance lasted 62 minutes 50 seconds, from 14:26:57 to 15:29:47. Both hosts returned HTTP 200 for `/up` and `/`. Honeycomb confirmed web and worker activity on the same revision. Render confirmed the original commands, maintenance off and both automatic deployments set to `checksPass`.

Production checks covered the Rails readers, including recommendation inputs, ordered Ratings definitions and sampled admin evidence. Signed-in browser checks ran locally. Recovery verification used the local restore and production backup controls. No hosted restore, live inference, reconciliation or catalogue reattribution ran.

## Release gates

Follow the [coordinated incompatible release convention](../development.md#coordinated-incompatible-releases). Old writers omit set IDs and old readers would include superseded links. Old assignment jobs carry a different keyword.

### Conditions of approval

The maintainer conditionally authorised this cutover, including loss of legacy Registry processing evidence **only after** observation verification. Use existing production infrastructure and isolated local rehearsal. Record UTC times, revision, operator, limits, comparisons and decisions privately. Stop on any missing prerequisite, unexpected difference, failed check, loss of isolation or expired cutoff. Keep holds during recovery. Never run inference, reconciliation or catalogue reattribution as a release check.

- Require green PR CI on the exact reviewed head, unchanged main and service configuration, fresh inventory, working dashboard, direct SQL and executor access, verified recovery options and an agreed time budget. Freeze unrelated releases. Record previous revisions and settings. The fallback must match the pre-window schema.
- Verify both automatic deployment holds, block admission, drain and prove isolation, secure a recoverable baseline **before merge**. Require green main CI and matching reviewed contents before deploying even the held target.
- Only the isolated worker Shell may execute migrations. The [observation guard](../../db/migrate/20261228120000_version_registry_film_qualities.rb) and [retirement guard](../../db/migrate/20261230120000_retire_registry_processing_history.rb) use separate process-local values. Never configure either on a service or run both steps with a single preparation command.

## PostgreSQL inventory

On 30 December 2026 at 13:46–13:48 UTC the existing operator connection verified the production endpoint directly over TLS 1.3 in read-only mode. PostgreSQL 17.12 reported 582 MB and 60 migration versions matching main through 20261217140000. The isolated 17.9 backup also recorded 20261208120000, absent from production and the migration files. The six relations below matched on ordered column names, types, nullability, constraint definitions and indexes. All checked constraints were validated and indexes valid and ready. Recheck before release. Do not alter migration history or widen network or credential access.

| Relation | Rows | Total bytes | Constraints | Indexes |
| --- | ---: | ---: | ---: | ---: |
| films | 4,837 | 42,852,352 | 4 | 3 |
| film_qualities | 98,346 | 15,212,544 | 4 | 5 |
| film_quality_assessments | 4,836 | 378,077,184 | 4 | 3 |
| qualities | 235 | 139,264 | 4 | 3 |
| quality_categories | 9 | 49,152 | 4 | 2 |
| schema_migrations | 60 | 32,768 | 1 | 1 |

4,826 films had links and 11 had none. There were 4,826 referenced and ten unreferenced assessments, no manual or mixed groups and no duplicate pairs. Existing memberships have film, quality and same-film assessment FKs, lookup indexes and unique film/quality. The vocabulary retains its category FK, category lookup and case-insensitive name indexes.

| Relation | Existing storage and change |
| --- | --- |
| `films` | Bigint PK, unique TMDB ID, Wikidata index and format check, object checks on metadata and Wikipedia. Add an indexed nullable bigint current pointer and FK `(current_film_quality_set_id,id) → film_quality_sets(id,film_id)`. |
| `film_quality_judgments` | New film FK, required model and inference version, JSONB input, support and provenance with shape check, timestamps. Unique `(id,film_id)` and lookup `(film_id,inference_policy_version,id)`. |
| `film_quality_assessments` | Retain film FK, film index and unique `(id,film_id)` to enforce same-film lineage on both sides. Add composite `(film_quality_judgment_id,film_id)` FK, selection version and lookup by judgment/version/id. At retirement remove all unlinked rows, `input` and the historical output constraint. Require judgment, version and selection-only output shape. |
| `film_quality_sets` | New film FK, unique `(id,film_id)`, history `(film_id,id)`, assessment index and same-film composite assessment FK. Unique observed baseline per film. Checked alternatives are observation time alone or assessment, acceptance time and policy. Generated writes require a completed linked assessment. |
| `film_qualities` | Keep ID, quality FK and index and both timestamps. Add required set key. Replace unique film/quality with unique set/quality. The temporary composite set/film FK protects observation. Retirement drops `film_id`, `film_quality_assessment_id` and their dependent indexes and FKs, then installs the simple set FK. |

Every new FK target has a unique key. No private account graph changes. The production login could use the owning role, create in public, create temporary tables, read and write all six relations including DELETE and use all five sequences. The operator could read the catalogue in a read-only session. No dedicated snapshot login was established. Verify the actual executor's ownership and rights below, runtime DML and sequence rights and the intended extractor's SELECT including sets and judgments after each step. Preserve existing grants. Stop if missing.

## Reader cutover

| Former source | 4B authority | Review check |
| --- | --- | --- |
| Film and Quality associations returned every link | Film reads through its current set. `FilmQuality.current` restricts reverse reads. History is available through sets. | Check preload, film page, admin detail and quality lists. |
| Initial admission inferred from links | The film must have usable sources and no head. The public result retains film, members and assessment and adds `film_quality_set`. The job and loaders preserve zero-match warnings. | Empty accepted heads still appear in the coverage query but cannot be initially assigned again. |
| Catalogue membership queried all film links | `FilmQualityMembership` selects only current members. Recommendations uses the same IDs, and Ratings still reads ordered `film.qualities`. | Compare candidate matches and definition IDs with the saved baseline. No Ratings storage change. |
| Admin evidence used embedded support | Follow the set to the assessment and its judgment. | Check generated probability and attributed source in rehearsal. All observed members lack evidence after cutover. |
| Snapshot counted all rows and exported linked assessments | One current-members CTE drives counts and referenced evaluations. | Match films, qualities, categories and link identities exactly. Baseline evaluation IDs and support become null. |

## Timing evidence and limits

The final local rehearsal restored a full pre-4B development dump into isolated PostgreSQL 17.9 in 17.16 seconds. It added manual and mixed membership and a synthetic account through the old build. The baseline had 4,835 films, 4,825 classified, ten absent, 98,303 links and 4,836 assessments.

- The window dump took 20.68 seconds and a separate restore 21.77 seconds. Checksum, schema, ownership, grants, sequences and row multiset digests across 52 tables matched. Source and restored checks took 8.58 and 9.45 seconds. The previous build read the restored data. With stubbed deletion storage, replay removed the synthetic account, session and rating ownership, skipped a repeat and left unrelated data intact (0.64 seconds).
- Observation took 1.26 seconds in Rails (2.00 elapsed). All 13 comparisons were empty (10.89 seconds). Without its opt-in retirement refused and legacy data remained. With simulated approval retirement took 4.86 seconds (5.55 elapsed). All ten business checks were empty again (0.22 seconds). Both migrations use a five-second lock timeout and hold exclusive locks through commit.
- All 4,825 heads were observed. No judgments, generated heads, remaining assessments, invalid indexes or unvalidated constraints. Catalogue, admin, Ratings definitions, membership and five recommendation results matched (0.74 seconds). SQLite format 1 pre/post imports took 2.79 and 0.74 seconds. Both-way comparisons (0.29 seconds) matched films, 235 qualities, nine categories and all link identities. Referenced evaluations fell from 4,824 to zero.
- Local web readiness took 0.54–0.76 seconds, a health job about 0.67 seconds and shutdown about one second. Only after verification, a single isolated assignment job using synthetic transport produced one judgment, one assessment and 28 memberships. The [migration test](../../test/migrations/version_registry_film_qualities_test.rb) also exercises failed, unapplied, missing and repeat observation cases, disabled retirement and a broken pointer.

Seven recent Render deployments took 68–226 seconds for web and 29–153 seconds for worker including builds. On `fb3e946c` these were 123 and 59 seconds. Outgoing web shutdown began about 119 seconds after replacement and worker scheduler shutdown followed its replacement by about 120 seconds. Neither a live deploy nor elapsed time proves exit.

The maintainer approved **90 minutes** from the first hold, replacing the provisional 30. The table records the agreed limits for this release. Local timings cannot predict hosted locks, PITR, queue delay or service recovery. No separate hosted rehearsal is required.

| Elapsed | Required progress |
| --- | --- |
| 0–15 min | Hold both services, gate traffic, drain, prove exits and isolation. Stop if drain exceeds 15 minutes. |
| 15–30 min | Verify backup and controls, merge and wait for main CI. |
| 30–45 min | Stage held target, verify executor, observe and compare. Do not start retirement after minute 45. |
| 45–60 min | Retire, repeat verification, boot exact builds and check safe execution. |
| 60–90 min | At minute 60 stop forward execution if unverified and enter recovery. Reserve 30 minutes for contingency and recovery decisions. Never reopen on a timer. |

## Production controls

At inspection both Frankfurt services tracked main with automatic deploys on `checksPass`. Web maintenance was off, health path `/up`, pre-deploy `bin/rails db:prepare`, start `bundle exec puma -C config/puma.rb`. Worker had no pre-deploy and started with `bin/rails db:prepare && exec bundle exec good_job start`. Both were live at `fb3e946cd2b87b23809610d77eae0fd6c78f8945`. Verify the Glutton workspace, production IDs, both commands, deploy hooks, pending builds, shutdown deadlines, database identity and absence of opt-ins before proceeding.

1. Verify access to [deploy settings](https://render.com/docs/deploys), [Shell](https://render.com/docs/ssh) and [backup and recovery](https://render.com/docs/postgresql-backups). Before downtime and again in the held target worker Shell, verify the revision and a **direct**, unpooled production connection using the existing service URL. Never print it. Compare identity privately with the operator session and run the rights checks below. Successful normal preparation and jobs on the previous release establish service connectivity only. Interactive Shell and recovery controls require live verification.

   ```sh
   printenv RENDER_GIT_COMMIT
   PGOPTIONS='-c default_transaction_read_only=on' bundle exec ruby -rpg -e 'PG.connect(ENV.fetch("DATABASE_URL")) { |db| p db.exec("SELECT current_database(), session_user, current_user, current_setting($$transaction_read_only$$), pg_is_in_recovery(), max(version) FROM schema_migrations").first }'
   ```

2. Once PR CI, preflight and recovery rehearsal pass, query Honeycomb production `glutton-production` over the preceding 15 minutes. Count web server requests by action, method, minute and revision. Cross-check recent known requests and Render HTTP logs for both hosts, ingestion latency, sampling, missing intervals and routes outside controller tracing. Exclude health probes, jobs and positively identified automation. Count uncertain interactive traffic as activity. Require 15 continuous inactive minutes and repeat immediately before the first hold. Record both intervals and coverage. Stop on insufficient telemetry.
3. In Settings turn Auto-Deploy Off on **both** services. Read back both settings, ensure no concurrent hooks, one-offs or queued releases, then enable [web maintenance](https://render.com/docs/maintenance-mode). Verify 503 on both public hosts. Separately freeze private and bypass access, console, admin imports, discovery, synchronous loaders, operator batches, retries and extracts. Drain requests, deliveries, refreshes, reassessments and jobs. Check the queue inventory below.
4. With deploys held, clear web pre-deploy and replace the web start command with the database-free [health responder](https://render.com/docs/health-checks) below. Set worker start to `exec sleep 1000000`. Inspect the queue after each save. If needed use Manual Deploy → Deploy a specific commit on the **current live SHA** for each. A restart can reuse old commands. Require only these processes, private 200 on `/up` and 503 elsewhere. The responder was exercised locally without a usable database.

   ```sh
   exec bundle exec rackup -E production -s puma -o 0.0.0.0 -p "$PORT" -b 'run ->(env) { [env["PATH_INFO"] == "/up" ? 200 : 503, {"content-type"=>"text/plain"}, ["hold"]] }'
   ```

5. Check instance IDs, outgoing Puma and GoodJob shutdown and actual exits. Require no old schedulers, claims, in-flight requests, producers or reconnects. Inspect `pg_stat_activity`, `pg_locks` including advisory and waiting locks, and `pg_prepared_xacts`. Account for every connection and repeat across the old shutdown interval. A forced exit, unexplained session or uncertain work blocks release.
6. Secure the full baseline below. Recheck both holds and exact PR head before merging. Wait for main CI, verify the merged tree and branch tip, then explicitly deploy that SHA on **both held commands**, still without pre-deploy. Verify live SHAs, settings, exits, isolation, backup and Shell access again. No application or automatic preparation may run before the second migration is verified.

## Assignment job transition

Discovery keeps `registry_assignment` and operators may use the default queue. Both submit one keyword hash with a single `film_id:` per execution. The old `film_ids:` array cannot run on the new worker. Inspect all queues at authorised preflight and again after the drain. Include future schedules, interrupted executions, outstanding retries and retained failures eligible for manual retry. Record job IDs and argument shapes privately, never argument values or raw errors in logs.

Production preflight found one old batch completed once on 25 December at 08:56 UTC. Its one film had accepted membership. Retain through ordinary retention and never replay. Separate reads counted 22,877 jobs and 22,878 executions across a sweep. No open, future, claimed, retried or errored jobs, orphaned, unfinished or failed executions, outstanding refreshes, reassessments or incomplete deliveries were found. Other activity was recurring domain dispatch (30 seconds), worker health (five minutes) and Ratings profile refresh dispatch (15 minutes). Seven connections including inspection, no lock waits, advisory locks, prepared transactions or idle transactions. Repeat all checks under the hold.

```sql
SELECT j.id, j.queue_name, j.scheduled_at, j.performed_at, j.finished_at,
       j.locked_at, j.error_event, j.executions_count, j.error IS NOT NULL AS has_error,
       jsonb_typeof(j.serialized_params->'arguments') AS arguments,
       jsonb_typeof(j.serialized_params #> '{arguments,0,film_ids}') AS old_batch,
       jsonb_typeof(j.serialized_params #> '{arguments,0,film_id}') AS single_film,
       e.error_event AS execution_event, e.finished_at AS execution_finished
FROM good_jobs j LEFT JOIN good_job_executions e ON e.active_job_id = j.active_job_id
WHERE j.job_class = 'Registry::AssignInitialFilmQualitiesJob'
ORDER BY j.id, e.created_at;

SELECT e.active_job_id, e.finished_at, e.error_event, e.error IS NOT NULL AS has_error,
       jsonb_typeof(e.serialized_params #> '{arguments,0,film_ids}') AS old_batch
FROM good_job_executions e LEFT JOIN good_jobs j ON j.active_job_id = e.active_job_id
WHERE e.job_class = 'Registry::AssignInitialFilmQualitiesJob' OR j.id IS NULL
   OR e.finished_at IS NULL OR e.error IS NOT NULL OR e.error_event IS NOT NULL;
```

Stop admission first. Let already authorised old work finish on the old build at its due time. Check the legacy per-film warnings and accepted state because a completed batch can contain failures. Preserve job IDs, schedules, retry metadata and execution history. Do not retry a completed batch on the new build. Review interruptions, partial outcomes and uncertain dispatches individually with the owner. Require zero runnable or outstanding old payloads and an explicit disposition for retained failures. Unknown shapes or work that cannot drain in time block cutover pending a separately reviewed transition. Never silently discard, split, resubmit, expedite or globally retry work.

## Preflight and baseline

Verify the target database and role, current schema, grants, index definitions and actual counts before applying the shared hold. Repeat after isolation. Use read-only sessions for inspection. Compare the complete ordered migration list to the expected files.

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
       has_table_privilege(current_user, c.oid, 'UPDATE') AS can_update,
       has_table_privilege(current_user, c.oid, 'DELETE') AS can_delete,
       pg_has_role(current_user, c.relowner, 'USAGE') AS uses_owner
FROM pg_class c WHERE c.relnamespace = 'public'::regnamespace AND c.relname IN
 ('films','film_qualities','film_quality_assessments','film_quality_judgments','film_quality_sets',
  'qualities','quality_categories');
SELECT current_user, has_schema_privilege(current_user, 'public', 'CREATE') AS can_create;
SELECT relname, has_sequence_privilege(current_user, oid, 'USAGE') AS can_use
FROM pg_class WHERE relkind = 'S' AND relnamespace = 'public'::regnamespace
AND relname IN ('films_id_seq','film_qualities_id_seq','film_quality_assessments_id_seq',
  'film_quality_judgments_id_seq','film_quality_sets_id_seq','qualities_id_seq','quality_categories_id_seq');
SELECT indexrelid::regclass FROM pg_index WHERE NOT indisvalid OR NOT indisready;
```

After isolation secure a full database backup and record the UTC recovery point before merge. Verify completion, identity, integrity, access, retention, restore route and deletion-log access. For PITR verify coverage through the drained timestamp. A catalogue export alone cannot restore private data or queued work. Save the pre-cutover read-only snapshot with the deployed extractor. Store exports privately outside the checkout.

During the window use a separate direct verification session allowing **temporary tables only** for writes. Commit each statement and leave no transaction open during DDL. Keep it connected. If lost, stop and reconstruct controls from the verified baseline before continuing. Compare manual and mixed groups and record failed and completed proposal totals. Keep source and provider content private.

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

**Destructive retirement.** Record the comparisons, reconfirm recovery access and record that all conditions of the maintainer’s explicit retirement authorisation have been met within the cutoff. Keep services and all writers isolated. Run only the second command. It refuses new judgments, empty or non-current observations and mismatched heads. It removes obsolete Registry processing including failed and unapplied rows. Leave Foundation, GoodJob, Ratings, Profile and operational history alone.

```sh
GLUTTON_REGISTRY_RETIREMENT=20261230120000 RAILS_ENV=production bin/rails db:migrate:up VERSION=20261230120000
```

Repeat the business checks above. Verify both versions recorded, no pending migrations, the final columns and constraints in the inventory, and zero rows in assessments and judgments. Compare [snapshot](../../script/film_knowledge/README.md) identities under the intended reader role. Verify the expected loss of exported processing evidence. Check signed-in filters, film pages, baseline evidence, coverage, Ratings definition order and recommendation inputs before resuming. Test generated evidence and the serialised single-film job only in isolated rehearsal with stubbed transport.

## Controlled startup

1. Verify main and both held SHAs again. Restore web start and pre-deploy exactly, still under maintenance with auto-deploy off. Inspect queued builds after each change and deploy the specific merge commit if needed. Verify the live revision, private health and affected reads. Keep the worker gated until these pass.
2. Verify the temporary queue is empty. Deploy the worker on the same SHA with the following locally tested command. GoodJob 4.22.1 can fall back to Rails cron settings with the flag alone. Clear the process schedule and abort if still enabled. Verify no other queues or schedulers started.

   ```sh
   GOOD_JOB_CLEANUP_INTERVAL_JOBS=0 GOOD_JOB_CLEANUP_INTERVAL_SECONDS=0 exec bundle exec ruby -rgood_job/cli -e 'GoodJob::CLI.within_exe=true; require "./config/environment"; GoodJob.configuration.options[:cron]={}; abort if GoodJob.configuration.enable_cron?; GoodJob::CLI.start(ARGV)' start --queues=pf_4b_canary --threads=1 --no-enable-cron --poll-interval=1
   ```

3. From the matching Shell run `bin/rails runner 'ReportWorkerHealthJob.set(queue: :pf_4b_canary).perform_later'` once. Verify the specific execution finished successfully on that worker. Inspect queues again before resuming ordinary work. Stop on any unexpected jobs or legacy payloads.
4. Restore the original worker start command and deploy the exact SHA. Confirm previous exits, normal queues and schedules, successful ordinary execution, no pending migrations, matching revisions, telemetry and logs. Restore private clients, admission, public traffic and producers in steps. Verify both public hosts and catalogue health. Check branch tip and pending deploys before restoring and reading back both `checksPass` settings. Record timings, comparisons, service health and any remaining concerns. Close control sessions and dispose of private exports under the retention policy.

## Recovery constraints

Follow [shared recovery](../development.md#coordinated-incompatible-releases). Preserve the database and holds on failure. Neither migration has a destructive down path.

- Before observation commits, verify rollback, versions, schema, controls and job state before considering the previous builds. For a failed retirement transaction verify that the observation and all historical controls remain intact.
- After observation, old writers are unsafe. Keep all clients isolated. Establish the exact committed state, prefer a verified forward correction and repeat both verification gates before retirement. If retirement has committed, even old reads can fail. Keep the new schema for forward repair with compatible builds, then repeat final checks and controlled startup. Never regenerate evidence.
- For fallback after either commit, require a separate validated restore at the drained point and the matching previous SHA on **both** clients. Render PITR creates a new instance. Escalate any resource, routing or data-loss decision outside the approval. Validate full schema, table contents, sequences, grants and old reader compatibility. With the isolated restore explicitly targeted and restricted deletion-log reader outside the services, run `ACCOUNT_DELETION_RESTORE_DATABASE="$restored_database" bin/rails identity:replay_account_deletions` using the actual name. Verify deletions and unrelated records. Stop on failure. Account for every intervening write, retry, schedule and external effect including mail before reconnecting. Never replay jobs indiscriminately.
- Hosted recovery duration, PITR provisioning, live deletion-log access, actual drain and held starts cannot be established by the local exercise. Escalate uncertain integrity or recovery at once. Preserve the holds past the cutoff if necessary.
