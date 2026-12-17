# Increment 1B AI storage cutover

**Prepared procedure. Production authorisation and execution are pending.** The verified Increment 1A rollback candidate is `e3059ab79e56732bc23022e89fb4e7504a8b8092`. Reconfirm the live commit and deploy on both services before the window. Keep the PR in draft until the owner authorises the cutover and the pre-merge safeguards below are in place.

Increment 1B uses the existing web pre-deploy command, `bin/rails db:prepare`, to run the ordinary Rails migration. The worker keeps its existing command, `bin/rails db:prepare && exec bundle exec good_job start`. Its prepare step must run only after web has migrated, when Rails should report no pending migration. Keep 1A processes on the legacy schema and start only the matching 1B worker on the renamed schema.

## Verify before approving the window

- Record both Render deploy IDs, current commands, effective database targets and runtime roles, configured shutdown deadlines and automatic deployment settings. Verify the web pre-deploy role has DDL authority and uses a direct PostgreSQL session. Verify access to Render maintenance, suspension, deploy and recovery controls. Record an accessible recovery point and who can invoke it. [Render PostgreSQL recovery](https://render.com/docs/postgresql-backups)
- Confirm the worker's graceful shutdown under suspension and **which commit Render starts when the service leaves suspension**. Verify on an authorised equivalent Render worker or obtain confirmation from Render covering the exact sequence. The public APIs document suspend and resume by service ID, and separate deploy-by-commit. Resume has no commit argument. The docs do not establish that a target build can be staged while suspended or that a pinned deployment can bring it back without first starting the previous build. Do not assume a bare Resume will select the new build. If Render can only start the prior 1A worker first, or the intended path remains unverified, the simplified procedure is blocked before any merge or DDL. [Suspend service](https://api-docs.render.com/reference/suspend-service-1) · [Resume service](https://api-docs.render.com/reference/resume-service-1) · [Deploy by commit](https://api-docs.render.com/reference/create-deploy)
- Verify that Render maintenance returns its maintenance response on both public hostnames without admitting requests, that internal health checks still work, and that private application clients and operators can be held separately. Render's pre-deploy runs while the old web can still operate. Glutton's web uses GoodJob external mode and its configured `/up` route is the Rails boot-health endpoint. Confirm that remaining health checks and any approved web processes do not access the affected schema. If an old web client can still access it, stop before merging. [Render maintenance mode](https://render.com/docs/maintenance-mode) · [Render deploy sequence](https://render.com/docs/deploys)
- Agree the maintenance duration, worker-drain limit, rollback decision-maker and cutoff. Repeat the read-only user activity, queue, event, deployment and session checks immediately before the window. Account for all private traffic, scheduled work, one-offs, operator connections, catalogue extraction and other readers or writers. The earlier quiet observation was a snapshot.

## Ordered release

| Step | Operator action and required evidence |
| --- | --- |
| 1. Freeze and gate | Disable both Render auto-deploys and freeze other releases before merge. Wait for unrelated deploys and one-offs to finish and prohibit new ones. Enable Render public maintenance and verify both public hostnames. Gate private clients separately. Stop operator access and catalogue extraction and let in-flight web requests finish. Verify the remaining health traffic cannot use the affected schema. |
| 2. Drain and suspend the worker | Stop incoming job producers and monitor the currently executing jobs. Apply the verified Render suspension path with enough time for GoodJob's graceful shutdown. GoodJob handles TERM by shutting down its scheduler, poller and cron and draining executing jobs subject to its deadline. Verify the old instance exited and cannot reconnect, scheduled enqueueing stopped, and active jobs finished. Verify the worker's database sessions and execution locks are gone. Allow unexecuted jobs to remain in PostgreSQL. If there was a forced termination or an uncertain outcome, stop and reconcile it before DDL. |
| 3. Authorise merge | Verify the recovery point, both traffic gates, the suspended worker, remaining sessions and prepared transactions, and the rehearsed procedure that admits only the target worker. Obtain the owner's separate authorisation before changing draft status or merging. Keep auto-deploy off and record the exact merged SHA. |
| 4. Deploy web and migrate | Manually deploy the exact merged SHA to web with the existing commands. Its pre-deploy runs `bin/rails db:prepare` as the single forward migration executor. Keep the worker suspended. Verify pre-deploy succeeded, the migration version committed, the three renamed tables and columns exist with their constraints, and the trigger function uses the new names. Verify the new web build privately, including DB-backed history and provenance. Keep public maintenance active. |
| 5. Deploy or resume the worker | Follow only the confirmed Render procedure that brings up the exact target SHA as the first running worker after suspension. Verify the same SHA as web, a no-op `db:prepare`, worker startup, completion of a GoodJob sweep and preservation or normal consumption of pending work. If the old build would start first, keep the worker suspended and apply the rollback decision. |
| 6. Verify release and reopen | The existing production post-deploy workflow checks for both exact live SHAs before enqueuing anything. Verify its successful one-off and durable receipt. If it timed out during the window, retry after both services are live. If the workflow was deliberately held and no run exists, use the existing `release:enqueue_post_deploy[COMMIT]` command from the matching worker build and verify the same receipt. Check job progress, scheduled work and errors. Then remove public maintenance, release private gates and restore the original automatic deployment settings. [Historical release receipt](third_party_services.md#retired-deployment-receipts) |

Render supports a specific-commit deploy with auto-deploy off. Verify that no unintended deploy can be queued while the worker is suspended. A service status or a quiet database sample alone does not establish that old processes cannot reconnect. Leave the normal GitHub post-deploy workflow unchanged and account for any prior release runs. Its bounded wait can expire while the manual release is in progress.

## Non-production rehearsal

Rehearsed on disposable PostgreSQL 17.9 using 1A and 1B code and synthetic fixture data. The standard web command `bin/rails db:prepare` applied the forward migration. Rails' standard versioned down task restored the original schema and grants, and another `db:prepare` reapplied the rename. The migration body took about 4 ms per direction under uncontended local locks. This timing excludes builds, startup, drainage and operator checks.

A competing reader caused an immediate lock failure. An injected late index-name conflict rolled back the earlier DDL and left the migration version unapplied. Both directions preserved object identities, row contents, provenance, trigger behaviour and pending job compatibility. The 1B catalogue extraction imported into the existing SQLite format. That rollout used the release receipt mechanism in place at the time. Render suspension and resumption behaviour has not been exercised on a non-production Render worker.

## Rollback

Keep public maintenance and private holds in place throughout recovery. Use the verified 1A web and worker build after the legacy schema has been confirmed.

| Failure | Recovery |
| --- | --- |
| Before migration | Confirm legacy schema and the original migration version. Restore the verified 1A service state and check web and worker before reopening. |
| Transactional failure | Verify that the migration row, legacy names and function body are unchanged. Resolve the cause before trying again. Restore 1A at the agreed cutoff. |
| Ambiguous execution | Keep the worker stopped and clients held. Inspect the migration row, full catalog and trigger function in a new connection, and check for a running executor. Treat a mixed or uncertain state as a stop condition. |
| New web fails or the new worker cannot start | Keep clients held, suspend any running target processes that could use the database, and confirm isolation again. Prefer versioned reversal followed by the pinned 1A deploy when time and schema compatibility permit. |
| Failure after writes | Drain again. Confirm that 1A can interpret the writes and pending jobs. Prefer reversal when storage remains compatible, and reconcile any uncertain jobs or external effects. Use a forward fix if safer. |

From a separately verified target checkout and direct DDL connection, use the ordinary Rails reverse command after both 1B consumers have drained and stopped. Confirm that the target migration is the latest applied version and no other migration executor is active.

```sh
RAILS_ENV=production bin/rails db:migrate:down VERSION=20261216170000
```

Verify all three original tables, foreign-key columns and the original score-source function, then deploy the pinned 1A builds. A Render rollback alone cannot reverse PostgreSQL. The metadata-only reversal preserves compatible post-migration writes. Reserve PITR for cases where reversal or a forward fix cannot recover the original database safely. A pre-cutover restore creates a new database, omits later writes, and requires reconnection, reconciliation of jobs and receipts, and account deletion replay. [Render PostgreSQL recovery](https://render.com/docs/postgresql-backups)

When verification is complete, restore the existing release settings and retain the runbook and release evidence. Future provisioning and isolated disaster recovery use the ordinary Rails migration chain.
