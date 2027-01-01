# Glutton Profile and scoring cutover

## Production outcome

Slice 4D deployed at `f60326a5` after [main CI passed](https://github.com/adambelton/glutton/actions/runs/53139661258). The maintainer confirmed recovery verification, successful retirement of the legacy Profile processing table and restoration of healthy web and worker service. The production comparison preserved **35 Profile revisions, 183 original journal references, 115,664 rating scores and 98,346 Registry memberships**. No production reconciliation was initiated.

The verified release recovery point covers this cutover. Continuity of [managed point-in-time recovery](third_party_services.md#render-managed-backup-incident) remains a separate operational concern. The [populated local rehearsal](#populated-local-rehearsal) used different data. [Slice 4E](../ai_artefact_implementation_plan.md#8-slice-4e--cross-workload-verification-and-closeout) verified the combined workflows separately.

**Historical procedure.** The one-time production gates below are complete. Do not repeat them, apply the retired schema to a running service or start a pre-cutover writer. The planned timings are estimates from before the release.

## What changes

[Service comparison and lifecycle](../ai_artefact_cutover_design.md#workload-comparison-for-4d) · [Implementation scope](../ai_artefact_implementation_plan.md#7-slice-4d--glutton-profile-synthesis-lifecycle)

| Before | After | Preserved contract |
| --- | --- | --- |
| `film_quality_judgments.support` | `probabilities` | Native JSONB column rename. The extractor still emits SQLite format 1 `support`, including the original string keys. |
| `RatingEvidenceJudgment`, `rating_evidence_judgments` | `RatingQualityJudgment`, `rating_quality_judgments` | Same foreign keys, batch IDs, question IDs, values and origins. |
| `CheckJournalEvidence`, `CheckProfileEvidence`, `EvidenceQuestions` | `ObtainJournalJudgment`, `ObtainProfileJudgments`, `EvidenceJudgmentRequests` | Preserve native answers, batch scope and journal precedence. `MAXIMUM_PAIRS` becomes `MAXIMUM_QUALITIES`. The `check_journal_evidence` and `check_profile_evidence` assets become `journal_evidence_questions` v1/v2 and `profile_evidence_questions` v1. |
| `Rating#apply_quality_assessment!` and `assess-rating-qualities` | `Rating#accept_quality_set!` and `score-rating-qualities` | Whole-set acceptance, comparison clocks, frozen baseline weights and metadata-only monitoring. |
| `RatingQualityReassessmentRequest`, `rating_quality_reassessment_requests` | `RatingQualityScoringRequest`, `rating_quality_scoring_requests` | Outstanding target per viewer and revision. Retain IDs and timestamps. |
| `GenerateTasteProfile` and combined synthesis | `JournalEvidence`, `ObtainTasteProfileInference`, `BuildTasteProfileSynthesis` and `PublishTasteProfile` under `RefreshTasteProfile` | Native Agent and prompt v2, incremental context, private ownership, visible history, original citation offsets and request generations. |

## Historical storage decision

The maintainer chose to preserve accepted business history and retire all superseded syntheses after observation, following Registry and Ratings. Every revision uses the same published fields. Keep the ID, direct Profile ownership, order, dates, narrative and annotations including offsets. Add nullable `summary` and ordered `journal_references` with each rating ID, film ID, saved title and release date. Resolve text from the exact original submission under its owner. For example, an equivalent rating 102 never changes the quote or offsets on a revision citing 101. A missing summary retains Home’s first-paragraph fallback. An intentionally empty summary stays empty.

| Layer | Information retained |
| --- | --- |
| `taste_profile_inferences` | Complete specialist result after schema and domain validation, exact journals and source context, policy, model, usage and optional earlier same-owner `basis_inference_id` and change manifest. |
| `taste_profile_syntheses` | The retirement gate removed the entire legacy table and old revision FK. `BuildTasteProfileSynthesis` now derives publication fields in memory. |
| `taste_profile_revisions` | Accepted display content and original journal references. New publications record `processing_policy_version` and link directly to the same-owner `taste_profile_inference_id` when generated, including no-pattern results. Clearing has only the version. Observations have neither. |

**Failure recovery.** An invalid specialist response, including an unsupported citation, creates no successful inference. Investigate the rejection before retry. If projection or publication fails, retain the committed inference and prior publication. Retry through the existing job, allowing the producer to resolve compatibility and the projection to recompute offsets. Verify one accepted revision and one scoring request for an advance. An equivalent replay has neither effect.

The direct owner FK replaces reliance on deletion through the synthesis. Both scoring references to revisions are checked at transaction commit, allowing account deletion to finish both cascade paths. Missing submissions, incorrect owners or changed text must stop retirement. Preserve observed empty publications without assigning a processing origin. The array and relationship checks carry no supporting-film threshold. Determine historical origin from recorded provenance alone. The old comparison notes are derivable in order. No reader requires the old request, response, prompt digest or source paragraphs for display.

**Inference cost after cutover.** The first legitimate invocation without a compatible baseline uses all eligible journals and carries forward no conclusions. Apply the current versioned minimum (two films in v2) and clear deterministically below it. Every trigger resolves the same current evidence, including Wikipedia context. A context change alone schedules nothing. Incremental context is compatible only within the same inference policy and model. With 20 journals processed under v2 and a new journal, v2 can extend previous conclusions. A change to v3 rebuilds from all 21. A processing-only change can reuse a compatible inference even after an intervening publication. An unpublished inference can supply context after a failure. Budget for first calls on an explicitly authorised reconciliation. Migration, deployment and observing absent provenance enqueue nothing.

## Authorisation and isolation

1. Follow the [coordinated release procedure](../development.md#coordinated-incompatible-releases). Obtain separate approval for the window, exact reviewed PR and merge, migration executor, retirement, recovery resources and reopening. Require green CI. Budget the critical path with separate allowances for build, main CI, drain, verified recovery and operator decisions. Stop before any step that would consume the recovery reserve.
2. Confirm Glutton workspace and production service/database identities, exact source commits, startup commands, automatic deployment settings, available disk, privileges, direct connections, extensions, sequences, policies, triggers, views, exports, dashboard queries and external consumers. Include the [4C inventory](ratings_scoring_cutover.md#before-scheduling) adapted to the deployed schema. Check GoodJob pauses and queue selectors for names and labels. Stop for unaccounted dependencies, locks, payload variants or uncertain provider outcomes.
3. Freeze other releases. Hold web and worker automatic deployments before merge. Isolate traffic and all producers, cron, manual retries and workers. Drain running jobs, confirm outgoing instances are gone, inspect sessions and classify interrupted attempts before touching DDL. Do not acknowledge a generation, remove a marker or discard a pending job to get through the gate.
4. Take a **fresh, verified independent logical backup** of the drained state using the [4C snapshot, encrypted archive, restore and comparison procedure](ratings_scoring_cutover.md#independent-logical-backup). Verify private reopening, checksums, matching controls, recovery access, roles, grants, sequences and deletion-log reader. Keep the [managed backup incident](third_party_services.md#render-managed-backup-incident) separate. A prior release archive cannot establish this recovery point.

## Proposed release window

Allow **90 minutes** from first hold, including 40 minutes reserved for recovery. The [4C release](ratings_scoring_cutover.md#production-outcome) took 37 minutes 16 seconds. Its main CI took about eight minutes and the verified dump and local restore fit inside four minutes. Local 4D database gates each took under a second, but hosted startup, operator decisions and independent comparisons dominate elapsed time. Reconfirm these allowances and replacement capacity before booking.

| Elapsed minutes | Finish by the end of this interval |
| --- | --- |
| 0–6 | Freeze, hold both automatic deployments, enable maintenance, isolate producers and workers, remove web preparation and replace both commands with database-free holds. Verify retirement of old processes and drain. |
| 6–12 | Verify the fresh encrypted snapshot, checksum, isolated restore, deletion reader and drained baseline. |
| 12–24 | Merge only with authority, verify main CI and start matching held builds. |
| 24–32 | Apply naming and observation through `20261231162000`, compare all controls, decide on retirement, run only the approved final migration and compare again. |
| 32–45 | Privately verify matching web and restricted worker, restore normal consumer and scheduler operation and prove outgoing processes exited. |
| 45–50 | Reopen in stages, verify both hosts and restore both `checksPass` triggers last. |
| 50–90 | Keep available for recovery, including restricted provisioning, restore, integrity comparison, deletion replay, routing and startup. Hosted replacement duration remains unmeasured. |

Recheck the latest 15 minutes of activity immediately before the first hold. Stop if coverage is incomplete or unexplained activity remains. Record absolute deadlines and check remaining time before each stage. Protect the reserve even if the forward path runs late. If safe recovery needs more time, keep traffic isolated and escalate.

The maintainer may authorise retirement in advance only for the agreed tree, executor, window and exact losses at gate 3. Require confirmed isolation, green main CI, matching held builds, a fresh verified drained recovery point, working deletion reader, approved replacement access and cost, unchanged obligations, zero unexplained comparison differences, only the retirement version pending and enough remaining time. A failed or uncertain condition voids conditional authority. Stop for a new decision.

## Pending work

The shared queue changes from `ratings_assessment` to `ratings`. Check `good_job_processes.state` and the actual start command. Production used the wildcard selector `*` at preflight. Preserve it for normal startup. Only replace `ratings_assessment` with `ratings` in explicit lists, preserving all other queues. Keep the temporary health-only worker isolated from ordinary jobs and cron. Update scoring outcomes from `assessed` and `already_assessed` to `scored` and `already_scored` for new operations. Retain existing traces as recorded. Update job and operation filters and `wait.reassessment.seconds` to `wait.scoring.seconds`. The scoring reconciliation task is now `ratings:reconcile_quality_scoring_policies`. [Scopes and recovery](../assessment_reruns.md#assessment-policy-changes)

| Work | Transition |
| --- | --- |
| `Ratings::AssessRatingQualitiesJob` | `Ratings::ScoreRatingQualitiesJob`, one rating ID. Label `ratings-assessment:ID` becomes `ratings-scoring:ID`. |
| `Ratings::ReassessRatingQualitiesJob` | `Ratings::ScoreRatingQualitiesForUserJob`, viewer and published revision IDs. Label `ratings-reassessment:ID` becomes `ratings-scoring-user:ID`. |
| `RefreshTasteProfileJob`, `DispatchPendingProfileRefreshesJob` | Queue only. Preserve manual keyword, labels, scheduling and processing links. |

For unfinished rows change job and serialized class and queue together, including scoring class concurrency keys and exact targeted labels. Retain all arguments, retries, other labels, timestamps, priorities, UUIDs and schedules. Every execution and finished job keeps its original representation. The activity reader recognises original names for preserved history without loading old classes. After a completed failure use the current scoped entry point only on explicit retry authority after checking applicability, outstanding obligations and possible billing. Do not retry a removed class from a historical dashboard entry. Interrupted or scheduled retries with unfinished jobs retain their own pending delivery. Stop for live locks, unrecognised forms, unexplained missing wakeups, unexpected queue settings or ambiguous effects.

## Migration and verification gates

Use a single authorised executor at the reviewed main SHA after main CI and renewed checks of isolation and backup. Keep a direct `psql -X` session with `ON_ERROR_STOP` and stable time zone open throughout. Never log private rows.

1. Run [baseline.psql](../../script/profile_cutover/baseline.psql) before DDL. Reconcile every outstanding revision and refresh generation with its owner, pending job, arguments, processing markers, delayed retries and schedule. Include pending requests awaiting dispatch. Capture counts, reader comparisons and digests privately.
2. Under isolation set `GLUTTON_PROFILE_CUTOVER=20261231160000` only for the authorised executor and run `bin/rails db:migrate VERSION=20261231162000`. Verify migration versions, constraints, sequence ownership and indexes from a fresh connection. Run [verify.psql](../../script/profile_cutover/verify.psql) and [verify_processing.psql](../../script/profile_cutover/verify_processing.psql) in the original session. Require zero discrepancies. Check Home preview and fallback, Profile changes, saved claims and exact character slices, feedback, historical and current scores, recommendations, film and admin displays, catalogue export and authorised job deserialization. Confirm no profile inference or reconciliation started.
3. **Stop before irreversible retirement.** Require verified recovery, all zero differences, owner approval for irreversible loss of historical processing and only version `20261231163000` pending. Under continued isolation, set `GLUTTON_PROFILE_RETIREMENT=20261231163000` only on `bin/rails db:migrate:up VERSION=20261231163000`. The [retirement migration](../../db/migrate/20261231163000_retire_taste_profile_processing_history.rb) rechecks projection and ownership before detaching links, deleting processing rows and removing `input`, `output` and duplicate `notes`. Require success and independently confirm the committed version. Repeat `verify.psql`, then run [verify_retirement.psql](../../script/profile_cutover/verify_retirement.psql) instead of `verify_processing.psql`. Require zero discrepancies, zero fabricated origins, no stale columns and zero new processing. Repeat reader controls and verify link integrity and the original revision order. No mixed-version web or worker can reopen.
4. Follow [private startup and validation](third_party_services.md#production-deployment-validation) with matching target SHAs. Verify web readiness, queue selector, worker completion, schedule and outgoing retirement. Reopen consumers, producers and traffic in order with sign-off. Restore and verify both CI-gated automatic settings.

On any discrepancy, unexpected side effect, ambiguous exit or time-limit breach, keep services held. Inspect committed versions from a fresh connection before retrying. Before DDL the drained source and old builds remain a fallback. After DDL hold for forward repair or restore the verified drained archive in isolation, reconcile post-snapshot effects and replay deletions before exposure. Verify preserved obligations, old selectors and matching clients before switching. Application rollback alone cannot undo renames or recover retired data. After reopening reconcile subsequent writes separately before restoring anything.

## Populated local rehearsal

The local development source predated 4C. An isolated restore advanced through both 4C gates before the rehearsal snapshot. The rehearsal databases had no schedulers or consumers. The seeded snapshot included three scoring targets, three refresh generations, one processing marker, a scheduled rating, user and dispatcher jobs, interrupted work, retry and finished success/failure cases. Storage-only synthetic fixtures linked 35 judgments and 35 assessments to all 35 existing revisions. No provider processed any local data.

| Local step | Result |
| --- | --- |
| Custom dump, checksum and independent restore | 2.341 s dump, SHA-256 matched, 3.026 s restore |
| Naming and observation | 0.639 s elapsed, original links and processing bodies intact |
| Retirement without flag | Refused in 0.518 s, version unchanged at `20261231162000`, no differences |
| Authorised isolated retirement | 0.613 s elapsed, zero processing rows or fabricated links |
| SQL controls | About one second per comparison, zero differences across 220,614 business and request rows, 15,625 expected jobs and 15,618 unchanged executions |
| Deletion replay and duplicate replay | 0.100 s combined with constraints checked before rolling back. Only the selected account’s data disappeared, including linked scoring records. |

Matched 1,627 ratings, 4,364 sets, 106,543 scores, all revision identities, timestamps, narratives, annotations, summary states, offsets and 183 original journal references. Twenty-seven summaries were absent. All ten owners’ current saved Profiles, claim counts and previews matched. All nine pending Ratings jobs deserialised. With synthetic absent ratings, a rolled-back GoodJob run surfaced the interrupted attempt and completed both scheduled deliveries when due. Completed jobs stayed unchanged. [Naming tests](../../test/migrations/normalize_quality_scoring_names_test.rb) check exact keys and numeric precision. [Retirement tests](../../test/migrations/retire_taste_profile_processing_history_test.rb) reject ownership and projection drift. [Workflow tests](../../test/services/ratings/taste_profiling/profile_artefacts_test.rb) exercise the first baseline, subsequent increments, policy changes and recovery.

The separately authorised development upgrade verified a fresh backup against 96 table and sequence controls, applied both 4C and 4D gates and checked all ten current reader projections on each side of 4D retirement. The final schema was also rehearsed on a restored development copy before replacing the empty provisional processing tables locally. All 35 publications and current readers matched. The final review removed cardinality rules from two checks. Replacing only those checks in a guarded development transaction preserved all 35 publications. The resulting Profile schema matched both fresh migrations and the populated upgrade. The local results do not establish hosted timing, recovery access or production readiness. Take a new verified recovery copy for a future production window.
