# Ratings scoring cutover

**Release pending.** This is an incompatible change to one production database and both application services. No merge, deployment, production migration, retirement, inference or reconciliation is approved here. Follow [coordinated incompatible releases](../development.md#coordinated-incompatible-releases). Use the [Registry controls](registry_attribution_cutover.md#production-controls) as exercised procedures. Reconfirm all settings, time limits and permissions for this release.

## Evidence from the local rehearsal

The revised rehearsal used two isolated PostgreSQL databases. The trial restored local development data. The recovery copy restored the trial after pending work was added and before observation. No job execution, provider calls, reconciliation or production access. Neither population nor timings predict production.

| Control | Local finding |
| --- | --- |
| Before | 1,627 submissions, 4,364 applied groups, 106,543 contributions and 35 published Profile revisions. No unapplied assessments. The local source had 14,345 completed jobs and no outstanding requests. |
| Representative pending work | Added two reassessment requests targeting current revisions with corresponding wakeups. Added three refresh generations, two queued refresh jobs and one matching processing marker. One generation awaits dispatch. One additional rating job is scheduled for the future. The marker simulates interrupted work without a running worker. |
| Both gates | All 14,350 job rows, 14,345 execution rows, five unfinished jobs, request rows and pending links matched after observation, after repeating observation and after retirement. Zero owner mismatches. The migration test deliberately changes a revision target, processing marker, job arguments and schedule to verify the controls detect drift. |
| Source derivation | Compared the pre-#135 boolean writer and #135 determination writer with their recorded decisions. Checked 2,506 inherited journal groups and 41 groups with inherited Profile decisions. Zero origin mismatches. |
| All members | 187 journal, 2,159 Profile and 103,902 baseline labels unchanged. Exactly 295 journal → Profile. Each had false journal applicability and an explicit matching Profile quality ID. No numerical correction. |
| Current members | Journal 56 → 42, Profile 486 → 500, overall rating 38,709 unchanged. Source display and source-based sort order may change. |
| Observe and repeat | 2.09 s in Rails for observation. Repeated the baseline insert, links, heads and sequence alignment on the isolated copy. No row, link or control drift. |
| Retire | 0.88 s in Rails. Zero differences on repeated controls. No generated sets or judgments, no invalid indexes or constraints. Set sequence called at maximum 4,371. |
| Readers | Identical digests before, after observation and after retirement for current IDs and contributions, totals, candidate match scores, unlock, historical numerical changes and sampled activity. |
| Recovery | Synthetic deletion replay on both schemas in rollback transactions removed 528 submissions and 12,656 members, retained 93,887 others and did nothing on repeat. Separate tests cover independently committed private work. |

## Before scheduling

1. Name owner, operator, reviewed commit, previous web and worker SHAs, recovery objective, decision checkpoints and absolute stop times. Require PR CI. Confirm the Glutton workspace `tea-dbs7ka67bikc73er22i0`, production database, direct endpoint, DDL role, both Shells and access to backup, restore and deletion-log reader. Never print credentials, journal or Profile content, job payloads or errors containing rows.
2. Rerun the inventory below read-only. Check actual disk, WAL and temporary space, migration history, sequence ownership, schema and table grants, triggers, dependencies including views and external readers, and table sizes. Rehearse both gates and restore locally with representative data, both application revisions, schedules and external effects disabled. Measure dump, comparisons, restore, deletion replay and restart. Inspect pending paid work and budget separately. No hosted rehearsal is assumed.
3. Estimate the full critical path from the first hold through drain, backup, merge and main CI, held builds, both gates, comparisons, private startup, job proof, reopening and settings restoration. Reserve measured recovery time plus hosted provisioning and safety margin. The previous Registry release took about 65 minutes of its own 90-minute allowance. Neither is a 4C limit. Do not start without an approved feasible window and drain deadline. At isolation, before merge, before each migration and before startup, stop if remaining time cannot cover the next step and reserved recovery. Escalate unknowns to the decision owner.

```sql
SELECT current_database(), current_user, current_setting('server_version'), pg_is_in_recovery();
SELECT version FROM schema_migrations ORDER BY version;
SELECT relname, n_live_tup, pg_total_relation_size(relid) FROM pg_stat_user_tables
WHERE relname LIKE 'rating%' OR relname LIKE 'taste_profile%' OR relname LIKE 'good_job%';
SELECT conrelid::regclass, conname, convalidated, pg_get_constraintdef(oid)
FROM pg_constraint WHERE conrelid::regclass::text LIKE 'rating%'
 OR confrelid='rating_quality_assessments'::regclass;
SELECT * FROM pg_indexes WHERE tablename LIKE 'rating%';
SELECT table_name,grantee,privilege_type FROM information_schema.table_privileges WHERE table_name LIKE 'rating%';
SELECT tgrelid::regclass,pg_get_triggerdef(oid) FROM pg_trigger
 WHERE NOT tgisinternal AND tgrelid::regclass::text LIKE 'rating%';
SELECT job_class,queue_name,finished_at IS NULL AS open,locked_at IS NOT NULL AS locked,
 error IS NOT NULL AS failed,error_event,count(*),min(scheduled_at) FROM good_jobs GROUP BY 1,2,3,4,5,6;
SELECT job_class,finished_at IS NULL AS open,error_event,count(*) FROM good_job_executions GROUP BY 1,2,3;
SELECT count(*) FROM rating_quality_reassessment_requests;
SELECT count(*) FROM taste_profile_refresh_requests;
SELECT application_name,usename,state,xact_start,wait_event FROM pg_stat_activity WHERE datname=current_database();
SELECT locktype, mode,granted,count(*) FROM pg_locks GROUP BY 1,2,3;
SELECT count(*) FROM pg_prepared_xacts;
```

Inspect argument **shape** privately for waiting, scheduled, interrupted, retryable, failed and orphaned executions. `AssessRatingQualitiesJob` still takes one rating ID and `ReassessRatingQualitiesJob` a viewer and revision ID. Reconcile with outstanding requests, Profile refreshes, domain deliveries and provider outcomes. Preserve compatible queued work and operational history. Stop on unknown payloads, uncertain billing, unexplained external dependencies or unapplied assessments. Never replay completed jobs or enqueue because observations lack evidence.

### Pending work controls

For rehearsal only, disable schedulers and consumers on a populated local restore. If pending cases are absent, use `RatingQualityReassessmentRequest.mark_pending!` with current published revisions and enqueue the ordinary revision wakeups. Use `TasteProfileRefreshRequest.request_or_supersede!` for multiple owners, enqueue a subset of refresh jobs via the external GoodJob adapter and use `begin_processing!` with one queued job ID to simulate an interrupted assignment. Include a scheduled single-rating job. Take the recovery copy at this point. Never seed production or run these jobs as part of verification.

The baseline captures complete request rows privately, including target revision, generation, processing generation and job ID. It matches pending reassessments by both arguments and checks the revision owner. Refreshes match the viewer and compare processing job and generation together. Left joins retain obligations awaiting dispatch. Review missing wakeups, stale markers and superseded jobs against the actual inventory. A marker by itself does not prove live execution.

Each gate compares those relationships and all request rows in both directions. Session-local whole-row SHA-256 digests cover every GoodJob job and execution, including identity, arguments, queue, schedule, concurrency, retries, locks, timestamps, errors and completion. Keep the session time zone and formatting unchanged. Record only counts and mismatch totals. Require zero `request_differences`, `refresh_differences`, `pending_work_differences`, `job_differences` and `execution_differences`. Hold on any change. Before recovery or reopening reconcile requests with valid queued work and authorised retry needs. Do not clear processing markers or replay paid work during comparison.

## Isolation and baseline

- Freeze releases and confirm inactivity with the paired Render and Honeycomb checks from [4B](registry_attribution_cutover.md#production-controls). Record commands, hooks, health routes, deployment settings and queue state. Before merge disable and verify both automatic deployment holds. Enable maintenance and confirm public 503s. Block private and bypass traffic, scheduled work, administrative writers, consoles, exports and manual retries. Drain active requests and jobs.
- Clear web pre-deploy. Deploy the 4B database-free health responder and worker `exec sleep 1000000` on the previous SHAs. Verify actual old process exits, scheduler shutdown, locks, prepared transactions, connections and absence of pending deployments. Do not rely on saved commands or restarts. Recheck inventory.
- Take a drained backup and record its checksum, restore point, retention and access. Verify recovery readiness and deletion-log continuity. Use a privileged private direct `psql -X` session from the reviewed repository, autocommit on. Run `\i script/ratings_cutover/baseline.psql` and keep that session open through both gates. These temporary tables contain private source data. Never export them to logs. If the session is lost, reconstruct controls from the verified backup before proceeding.
- Require zero unapplied groups, source identity, member owner and origin mismatches. Reconcile every member against exactly one original decision. Review the complete source transition matrix and authorise only explained corrections. The [independent SQL](../../script/ratings_cutover/baseline.psql) expands both explicit formats and both Profile formats. Journal true or a direct determination wins, otherwise an explicit Profile quality match wins, otherwise use the rating. The migration separately checks shapes, identities, permitted decisions and coverage. Investigate unknowns before any retirement.
- Capture reader controls below. With separate approval merge only the reviewed tree, wait for green main CI, check the exact tip and explicitly deploy it to both still-held commands. Reconfirm both holds, target SHA, backup and direct endpoint. Only the designated held Shell may run migrations. No automatic `db:prepare` or broad `db:migrate`.

## Two migration gates

For local rehearsal use an isolated restore, its explicit `DATABASE_URL` and `RAILS_ENV=test` instead of production. Stop local writers too. On a populated development upgrade use the intended development database and a verified backup. Fresh empty test databases need no flags. Never store the flags in service configuration.

**Observe.** Require exactly the two reviewed pending versions. Record exit, lock waits, timings and schema from an independent connection. Each migration is transactional with a five-second lock timeout.

```sh
RAILS_ENV=production GLUTTON_RATINGS_CUTOVER=20261231120000 bin/rails db:migrate:up VERSION=20261231120000
```

In the baseline session run `\i script/ratings_cutover/observed.psql` then `\i script/ratings_cutover/verify.psql`. Require zero differences, no judgments or generated sets and the called set sequence at the maximum ID (uncalled at 1 if empty). Check [original processing and links](../../script/ratings_cutover/observed.psql) and [bidirectional business comparisons](../../script/ratings_cutover/verify.psql). IDs preserve every applied group including identical applications. The old creation time is a comparison boundary only. Ratings without groups retain null heads. Compare old readers on the observed schema in isolation. Never enable the old writer. Resolve all differences before proceeding.

**Retire.** Require explicit destructive sign-off on the comparison results and loss of old assessment inputs, outputs, policies, probabilities, definitions, decisions and inherited links. Verify recovery point and access again. Only the second migration may remain.

```sh
RAILS_ENV=production GLUTTON_RATINGS_RETIREMENT=20261231130000 bin/rails db:migrate:up VERSION=20261231130000
```

Repeat `\i script/ratings_cutover/verify.psql` and the reader controls on the target build. Require zero assessment rows immediately after retirement, zero unapproved differences, no new work, no pending migrations and valid indexes, constraints, sequences and grants. Verify removal of `classification`, the two redundant member keys, input/output columns, source trigger and its function. Check same-owner FKs, unique set membership and required explicit source. Compare unaffected data and operational inventory. Close the private session to discard temporary copies.

## Reader controls

Run this read-only comparison in the matching isolated builds with the same catalogue and frozen job state. Capture digests privately, never viewer-level data. Use `ACTIVITY_KEY=assessment_id` with the previous readers before and after observation and `ACTIVITY_KEY=score_set_id` after retirement. Compare all viewers, all current film candidates and all submitted revisions. Sample first, middle and last submission boundaries per viewer for the live flow. SQL verifies every historical clock and identity. Check the separately authorised source shifts outside the numerical digests.

```ruby
require "digest"
abort unless ActiveRecord::Base.connection.select_value("SHOW transaction_read_only") == "on"
activity_key = ENV.fetch("ACTIVITY_KEY").to_sym
catalogue = Registry::FilmQuality.current.joins(:film_quality_set).pluck("film_quality_sets.film_id", :quality_id).group_by(&:first).transform_values { |pairs| pairs.map(&:last).sort }
checks = Hash.new { |h,k| h[k] = Digest::SHA256.new }
Ratings::Rating.joins(:rating_film).distinct.order("rating_films.user_id").pluck("rating_films.user_id").each do |uid|
  user = Identity::User.find(uid)
  calc = Recommendations::CandidateSelection::CalculateRecommendationMatch.for_user(user_id: uid)
  checks[:matches] << catalogue.sort.map { |film_id, quality_ids| calc.candidate(film_id:, quality_ids:).score }.inspect
  checks[:unlock] << Recommendations::CandidateSelection::RecommendationUnlock.unlocked?(user:).inspect
  scores = Ratings::RatingQuality.current_rating_qualities_for_user(user_id: uid)
  checks[:current] << scores.order(:id).pluck(:id,:score,:quality_id).inspect
  checks[:totals] << scores.group(:quality_id).sum(:score).sort.inspect
  ids = Ratings::Rating.joins(:rating_film).where(rating_films: {user_id: uid}).order(:id).ids
  changes = Ratings::QualityScoring::RatingQualityChanges.for_ratings(user_id: uid,rating_ids: ids)
  checks[:changes] << changes.sort.map { |id,set| [id,set.assessed,set.changes.pluck(:quality_id,:delta).sort] }.inspect
  ids.values_at(0,ids.size/2,-1).uniq.each do |id|
    flow = Ratings::QualityScoring::FlowQualityActivity.call(user_id: uid,since: Ratings::Rating.find(id).created_at,rating_ids: ids)
    checks[:activity] << flow.fetch(:quality_change_groups).map { |row| [row[:rating_id],row.fetch(activity_key),row[:changes].pluck(:quality_id,:delta).sort] }.inspect
  end
end
puts checks.transform_values(&:hexdigest)
puts Ratings::RatingQuality.current_rating_qualities_for_user(user_id: Identity::User.select(:id)).group(:score_source).count
```

Use `PGOPTIONS='-c default_transaction_read_only=on'` on the runner connection. Keep the old build available only for isolated reads against the pre-retirement schema.

## Recovery and reopening

- On an error, lost connection or ambiguous exit keep holds. Inspect actual committed versions, locks and data before any retry. Before a commit confirm rollback. Neither gate has a down path. After commitment prefer verified forward repair when safe. Never resume obsolete clients on an intermediate database.
- For fallback preserve the failed target, restore the drained backup or PITR into a separate isolated database and verify schema, grants, counts, sequences, controls and both matching previous builds. Confirm provisioning access and time before the window. Account for intervening writes, in-flight provider work and outbox effects. With the deletion log reader pointed at the correct log and the database connection verified, run `ACCOUNT_DELETION_RESTORE_DATABASE=<isolated-name> bin/rails identity:replay_account_deletions` on that restore only. Require repeat zero and verify deleted accounts, journals, Profiles, linked scores and any unaccepted private work are absent. Reconcile legitimate differences before routing traffic. Stop on missing log access or uncertain recovery.
- Under maintenance restore the original web command and pre-deploy, verify the reviewed SHA and private `/up`, history comparisons, Profile filters, film page, recommendation inputs and access controls. Use [controlled startup](registry_attribution_cutover.md#controlled-startup) with an empty `pf_4c_canary` queue substituted throughout. Ensure cron and cleanup are disabled. Verify exactly one `ReportWorkerHealthJob` completes on the correct restricted worker.
- After sign-off restore the worker command on the same SHA. Verify the prior scheduler exits, ordinary queues, pending requests, schedules, safety of resumed work, errors and health. Release producers then traffic, verify public routes, monitor job and request failures and check [deployment validation](third_party_services.md#production-deployment-validation). Restore both deployment settings last after checking queued builds. Record times and evidence. No automatic historical runs.
