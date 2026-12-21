# Glutton — AI artefact persistence and lifecycle implementation plan

**Status:** Agreed architectural specification. Slice 4A design ready for maintainer review.  
**Date:** 21 December 2026  
**Scope:** Registry film quality attribution, Ratings quality scoring and Glutton Profile synthesis  
**Baseline:** RubyLLM migration complete through Increment 3C; retirement deployed at `99ca8021`; closeout PR #225 merged. Exploratory report reviewed repository state at `5e9e4fea`. Slice 4A verified merged main at `c6e6c07e` (#225), with the same tree as the exploratory baseline.

## 1. Objective and delivery agreement

Normalise the existing AI workloads around independently meaningful, reusable domain artefacts. A successful inference must not be needlessly repeated because an assessment, a later inference or business acceptance failed. Changing a downstream policy should permit reconstruction from compatible upstream work. Previous accepted business state and its provenance must remain available after replacement.

This is a continuation of the completed RubyLLM migration, not a second AI framework migration. The five maintainer decisions in this document supersede conflicting recommendations in the exploratory report and older architecture plans.

Deliver one reviewable draft PR at a time, against the latest merged main. Every slice must be independently safe, tested and suitable for merge. Do not begin the next slice until the preceding slice has been reviewed and merged; do not merge or deploy autonomously. Report material design choices and deviations before implementing them. If a slice is too large to review or cannot safely be deployed as one unit, propose a smaller staged cutover with explicit invariants and obtain agreement. No slice may leave an unfinished behavioural change dependent on a later PR.

Use the existing task template and update the relevant working record, architecture documentation, implementation plan and maintainer reference in the owning slice. The specification is the review baseline; keep changes to it explicit rather than silently changing the target to match implementation.

### 1.1 Scope and numbering

The original Increment 4 (domain assessment, synthesis and acceptance) and Increment 5 (accepted-state versioning and provenance) overlap under the agreed lifecycle. Implement them together by owning workload, rather than refactoring all three persistence boundaries and then revisiting them all for accepted-state versioning.

Agreed delivery sequence.

- **4A — Contract, inventory and cutover design** (documentation and investigation only).
- **4B — Registry attribution lifecycle.**
- **4C — Ratings scoring lifecycle.**
- **4D — Glutton Profile synthesis lifecycle.**
- **4E — Cross-workload verification and closeout** of original Increments 4 and 5.

Keep 6 (conventional AI evaluations) and 7 (Film Analysis) separate. No actual film quality reattribution, editorial workflow, Film Analysis, evaluation infrastructure or historical reconciliation in these slices. Existing scheduled and requested business operations continue unchanged.

## 2. The five agreed decisions (normative)

### D1 — Artefacts define useful boundaries

An inference artefact is the useful, technically validated domain result of an inference, not an execution receipt or raw provider envelope. A business artefact represents the outcome produced for the owning domain. Both are standard persistence boundaries for the three workloads. Inference results earn independent persistence because reproducing them costs money and may not reproduce the same content.

Persist an intermediate artefact when it represents useful independent information, reviewable work, or a meaningful boundary for reuse, recovery or reconstruction. A service earns its place by producing a meaningful output or coordinating child operations; do not impose a fixed number of layers. In Registry and Ratings, the combined assessment earns its own persistence boundary. For Profile, inspect the existing synthesis and revision responsibilities; prefer reusing the synthesis entity or a minimal change over introducing a redundant intermediate record.

Persist enough validated content to reconstruct downstream work and establish provenance. Reference immutable input records rather than repeatedly copying their content where safe. Do not persist malformed or incomplete responses as reusable inference artefacts. Do not create an inference artefact when the result is deterministically obtained without inference. A technically valid response may fail downstream domain acceptance; that alone must not erase the useful inference result.

### D2 — Idempotent ownership and compatible reuse

Every independently persisted artefact has an owning operation responsible for acquiring or producing it, validating it, persisting it and determining compatibility. Consumers request the appropriate artefact without caring whether it is retrieved from persistence or newly produced. Resolve the required dependency artefacts before deciding whether the downstream artefact is compatible. An early admission check or deterministic no-op may avoid unnecessary dependency resolution when the business operation is not required.

An operation's compatibility is a function of its relevant inputs, effective policy/version and required result coverage. It is separate from eligibility to accept current business state. Reuse is independent of previous downstream success. A consumer references the identity of its dependencies, not their implementation, provider or compatibility algorithm.

- Use exact references to immutable inputs where sufficient; capture relevant mutable input values where necessary. Evidence identity alone is insufficient if material fields can change without changing identity.
- Every effective inference policy change requires a new forward-only version. Existing policies are already versioned; make version identifiers authoritative under that contract, not a new versioning system. Restoring earlier behaviour requires a new version. Preserve recorded historical snapshots and explicitly unknown version/provenance; do not infer equivalence from a missing version or label legacy work as newly produced.
- Separate inference configuration (model, prompt/questions, output contract and effective inference settings) from deterministic selection, composition, scoring and synthesis-processing policies wherever they independently determine persisted results. Version changes to effective artefact-producing rules, not mere refactoring. A scoring-only change must not invalidate a compatible assessment or judgment.
- Preserve applicability and coverage rules. Identical versions do not make different evidence, question definitions, answer IDs, models outside the effective contract or users interchangeable. Compare relevant mutable inputs and question identity; replace redundant policy-content comparisons only when version discipline and historical compatibility establish safety.
- Support reuse at useful granularity: a native judgment batch is a natural persisted artefact; individual validated answers may be reused when their exact question/evidence/policy scope permits. Queryable columns and indexes should follow concrete lookups and integrity constraints, not a generic fingerprinting scheme.
- Keep lookups deterministic where multiple compatible artefacts exist; do not aggregate contradictory generations or accidentally oscillate between accepted states. Preserve existing concurrency controls; ordinary idempotency is not an exactly-once external inference guarantee. Do not reintroduce attempt admission/reservations to close that residual window.
- Do not automatically regenerate or adopt new historical results because a policy is deployed. Existing reconciliation remains explicitly authorised and scoped. An explicit repeat of an eligible operation uses the new compatibility contract.

### D3 — Acceptance and supersession

Registry and Ratings follow the same principles: a complete accepted set is authoritative, replacement is atomic and superseded sets are retained. Existing assessment associations are a starting point, not a requirement to introduce a second parallel revision model.

- Distinguish an artefact that was produced, an artefact that was accepted and an artefact that is current. Neither the highest assessment ID nor row existence alone establishes authority. A complete accepted empty set must be representable distinctly from absence of assessment or acceptance. Preserve the existing initial-assignment behaviour unless the maintainer explicitly agrees a change to empty-result admission.
- Give a coherent accepted set an identity and provenance. If the same assessment can produce different business artefacts under different scoring/acceptance rules, the accepted set must distinguish those outputs; grouping by assessment ID alone may be insufficient. Choose the simplest compatible representation with enforceable relationships. Avoid a generic lifecycle superclass or shared acceptance engine.
- Under the owning lock/transaction, validate expected current heads, input freshness, applicable policy and domain admission/coverage rules; reject stale or invalid work without disrupting previous accepted state. Use exact accepted dependency versions where applicable. Idempotent re-entry must not append duplicate authoritative sets or repeatedly enqueue downstream work.
- Preserve history, original provenance, durable legacy associations, privacy and read semantics. Keep catalogue, recommendation, rating and admin reads current-aware. Do not fabricate acceptance dates, prior sets, inference content, policy versions or approval history.
- Extend Registry storage now to support future replacement, but retain initial-only public/service admission. No reassessment requests table, automatic reattribution, reattribution command/job, new UI or historical reassignment in this increment. Exercise replacement invariants through model/domain tests, not a new operational workflow.
- Profile already has immutable revisions and a current revision convention. Preserve these and transactional publication. No reason to force it into the same physical table layout as quality sets.

### D4 — Persistence and transaction boundaries

Registry and Ratings use the same sequence: independently persist each useful validated judgment required by an assessment, independently persist the compatible assessment referencing its inputs, and atomically accept the complete business artefact set.

A later inference or transaction failure cannot roll back an earlier committed inference or assessment. A failed database write of an inference cannot guarantee recovery of the provider response; accept that narrow interruption window rather than add generic delivery infrastructure. Do not hold a database write transaction open across inference. Recheck freshness at acceptance, not solely before dispatch.

For Profile independently preserve the validated specialist generation; persist the processed synthesis independently if it is a distinct useful artefact. Prefer using the existing synthesis representation appropriately, e.g. generation and publication processing as meaningful separate outputs, rather than copying the same narrative/response into three tables. Preserve the current publication transaction and immutable revision history. In all domains, a downstream failure cannot make a produced artefact authoritative.

Do not add a shared checkpoint service, transactional inference wrapper, provider-dependent domain branch, generic execution ledger or new durable attempt/content capture. Retain native RubyLLM configuration, context binding, transport, usage and instrumentation, and intent-oriented ActivityMonitoring. An artefact's provenance is not a second accounting ledger. Technical failures remain diagnosable using existing operational paths.

### D5 — Film Analysis extends the same conventions

A Film Analysis artefact may come from a Codex-assisted role, RubyLLM specialist, deterministic transformation or human contribution. Consumers depend on validated domain content and exact input/policy versions, not the acquisition mechanism. Submissions, curated knowledge, specialist analysis, editorial plans/review and published briefs have independently meaningful lifecycles. Technical validity, compatibility and editorial approval are distinct; approvals apply to exact versions.

Design the existing workloads for these conventions, not hypothetical shared infrastructure. Build Film Analysis intake, role contracts, dependency identity, review, knowledge/brief lineage and workflow scheduling in Increment 7. Start with meaningful artefact-level dependencies; refine granularity only when useful. Keep private journal evidence outside that pipeline. Registry remains responsible for any future use of authorised film knowledge for quality attribution.

## 3. Cross-cutting implementation requirements

### 3.1 Preserve existing behaviour

- Preserve the established domain semantics, inference prompts/schema/model/parameters, policy versions and current UI output unless an explicitly agreed change is documented. Split policy ownership without changing inference semantics or inventing a new interpretation for old records.
- Maintain RubyLLM 2.2.3 native Agent/Judge usage and deferred runtime context where required; do not undo the migration with wrappers, prepends, custom adapters, transport patches or direct provider SDKs. Retain technical response integrity and domain validation, refusal/malformed-output handling and distinction between technical failure and domain rejection.
- Preserve Registry threshold/category limits, Ratings journal precedence and scoring weights, Profile incremental synthesis and citation remapping, and existing no-inference paths.
- New code must not write to retired Foundation execution/attempt/content tables, revive Langfuse or duplicate usage/cost accounting. Historical Foundation records remain intact with existing deletion rules. Unknown costs remain unknown. Reuse should not be reported as a new inference.
- Keep ActivityMonitoring semantic invocation methods and metadata-only traces; application code does not call OpenTelemetry directly. Inspect logs, spans, job error paths and admin readers for exposure introduced by new persisted content.

### 3.2 Data model and provenance

Specify concrete models, keys, relationships, validations and indexes before each migration. Prefer domain-owned ActiveRecord records and normal associations. Capture enough protected input provenance and validated result to reconstruct downstream artefacts; no wholesale raw-response archive or duplicated journal/profile copies where durable references suffice. Preserve historically required evidence snapshots, citations and source rights. Validate that references belong to the same domain owner and applicable inputs; historical records must not be silently relabelled or rewritten to reflect a new policy.

Before removing embedded response fields or lineage keys, inventory every reader (including admin evidence, current-state queries, reconciliation, profile summary, provenance reporting and historical inspection). Preserve read support for legacy shapes or migrate verified content without loss. Do not keep unnecessary dual writes indefinitely; record the cutover and retirement criteria. If historical inputs cannot prove compatibility, preserve them for historical inspection, do not reuse them as new evidence. No live inference to backfill.

### 3.3 Privacy, retention and deletion

Registry content retains source/licensing and catalogue ownership constraints. Ratings and Profile content is private and associated with the owning user/account, rating lineage or profile; no cross-user reuse. If reuse across revisions of the same rating is safe, preserve exact origin and verify ownership, film, reaction, evidence/question applicability and deletion behaviour. Avoid depending on an input row that may legitimately disappear unless lifecycle and history constraints establish that reference is safe.

Preserve account deletion and restore replay coverage for all new records and derived/copy content, including unaccepted artefacts, detached historical entries and never-published profile generations. Handle owner deletion during inference without leaving orphan/private artefacts behind. Preserve legitimate historical accepted content under existing rules; do not introduce a new retention schedule or broad data collection. No private evidence, generated content, provider payloads or credentials in operational traces/logs. New artefacts must be accessible only through existing authorised domain/admin paths.

### 3.4 Safe migrations and releases

Inventory data volume, actual constraints, direct SQL/queries, old job payloads, web/worker overlap, supported rollback and current consumers. Prove migration of populated representative data before release, including legacy/manual/unlinked associations, failed/unapplied assessments, prior ratings and profile revisions. Make baseline observation distinct from historical acceptance time.

Prefer additive/compatible changes and an explicit cutover. If old and new code cannot safely coexist, propose deployment sequencing or split expand/backfill/cutover/contract work into independently reviewed PRs. No quiet destructive migrations or backfills that change the current visible result, trigger reassessment, or require new inference. Verify migration idempotency where applicable, database integrity, current membership/scores/revision equality and old histories before and after. Report limitations and rollback strategy; no actual production migration or release without approval.

## 4. Slice 4A — Contract, inventory and cutover design

**Purpose:** Establish a reviewable implementation design against current repository evidence before changing application schemas or services.

**Work:**

1. Read current main, AGENTS.md, domain guidance, task template, `docs/tasks/ai_artefact_boundaries.md`, AI architecture/maintainer/implementation plan, reconciliation guide, model/schema/migrations and critical tests. Confirm that prior migration closeout is unmodified. Trace actual source paths and entry points.
2. Inventory each existing artefact and its producer, caller, persisted form, readers, policy ownership, input scope, compatibility predicate, acceptance lock and transaction, failure path, historical/deletion/restore semantics. Identify all consumers of film qualities and rating qualities (including SQL, jobs, admin, views, recommendations, scores, activity and reconciliation).
3. Propose a concrete cross-domain quality-set lifecycle and identity, including same-assessment/different-output cases, current/empty/unaccepted/superseded semantics, how legacy/manual associations migrate, and how current read paths stay correct. Prefer existing models and relationships; demonstrate why a new record/column is necessary if proposed. Confirm whether Registry and Ratings can use analogous normal Rails associations without coupling.
4. Define per-operation compatibility and policy ownership. Inventory all existing versioned configurations and effective deterministic rules. Explicitly resolve policy version mapping, treatment of historical unknowns and content comparison removals. Include Registry source/vocabulary freshness, Ratings chronological profile coverage and latest rating guard, profile evidence compatibility vs current-head checks, Profile note grouping/context/remapping and publication policy freshness. Preserve current domain policy unless a difference is specifically approved; surface any genuine ambiguity for decision.
5. Propose judgement storage and answer-level reuse model, including batch identity, deterministic selection, per-answer lineage, compatibility across rating revisions and account deletion. Show representative before/after data and service call diagrams. Propose Profile generation/synthesis design and whether a separate processed synthesis earns its place.
6. Produce concrete per-slice schema/data migration and deployment designs, including representative query/invariant checks, compatibility between intermediate slices, live verification recommendations (if any) and rollback. Identify removable code paths and legacy readers.
7. Update roadmap to mark completed 1–3C and agreed 4A–4E covering 4 and 5; keep 6/7 pending. Remove stale technical ledger/attempt requirements and obsolete execution wording from active architecture/Film Analysis/reconciliation guidance while keeping historical records of decisions intact.

**Gate:** Documentation-only draft PR. No app/schema changes, backfills, paid inference or deployment. Link actual repository evidence, identify all decisions that require maintainer approval (especially schema, accepted-empty behaviour, policy mapping and currentness). Demonstrate that each later slice is safe to merge independently. Run repository documentation checks and CI as applicable. No implementation until design review is complete.

The [Slice 4A cutover design](ai_artefact_cutover_design.md) records repository evidence, proposed schema and policies, migration checks and the decisions pending maintainer approval.

## 5. Slice 4B — Registry attribution lifecycle

**Purpose:** Normalise the simplest judgment → assessment → accepted set path and establish Registry's supersession foundations.

**Relevant existing operations:** `FilmQualityJudge`, `AssessInitialFilmQualities`, `AssignInitialFilmQualities`, `Film#apply_initial_qualities!`, `FilmQualityAssessment`, `FilmQuality`. Confirm namespaces and actual callers. Existing selection: support descending then ID ascending, inclusive minimum 0.60 and category ceilings. Existing assignment persists a proposal before a separate freshness-checked application.

**Work:**

- Introduce the approved independent judgment representation and owning operation. Persist complete validated probability results and relevant input/question identity/mutable definitions/policy/provenance before selection. Native Judge owns its inference configuration; interpretation belongs to domain operations. Reuse a compatible judgment independent of whether any assessment was applied.
- Make selection policy independent of inference policy and version it under the agreed contract. The assessment service resolves judgment dependencies and persists/reuses a compatible assessment with selected IDs, selection decisions and sufficient provenance. Reference judgments rather than copy provider responses repeatedly. Keep historical admin evidence and failure reporting useful.
- Implement the approved coherent quality-set identity and acceptance semantics. Backfill observed current sets from actual existing associations (including manual/unlinked/mixed origins); preserve historical assessment links without claiming they were all accepted together in the past. Support representation of empty vs unassigned; preserve existing admission unless explicitly agreed.
- Update the owning film model and all current consumers to select only the current accepted set. Preserve catalogue filtering, recommendation inputs, Ratings quality definition capture, admin inspection and current membership. Supersession and replacement invariants must be enforceable and testable without adding reattribution functionality.
- Preserve initial-only checks, source and vocabulary locks/freshness, atomic association writes and no-op handling. Rejected/stale work must not alter accepted state. No automatic new Registry qualification, quality model or policy behaviour.

**Review and acceptance criteria (provider stubs/no paid inference):**

- [ ] Existing initial attribution yields the same qualities, ranking, threshold boundary/tie and category-cap outcomes.
- [ ] Identical eligible operation retrieves the same compatible judgment and assessment; no extra provider dispatch or duplicate acceptance.
- [ ] A threshold/cap-only change in a synthetic test reuses compatible probabilities and yields a fresh compatible assessment; no new inference. Changed question/source/definition/coverage/inference-policy cases are not reused. Do not change the production threshold to test this.
- [ ] Inject selection failure after successful judgment persistence; rerun without repeating inference. Inject application failure after assessment persistence; retry reuses assessment. Previous authoritative set stays unchanged.
- [ ] Missing, malformed, wrong-model, incomplete or out-of-range results cannot become reusable valid evidence or accepted quality sets; existing error semantics remain.
- [ ] Concurrent/manual intervening assignment and stale source/vocabulary/policy preserve current state; invalid provenance links rejected.
- [ ] Tests distinguish never accepted, completed unapplied, accepted empty (where allowed), current and superseded; atomic replacement contract does not mix sets or erase history. Existing initial workflow remains initial-only.
- [ ] Migration demonstrably preserves every existing current quality association, original provenance and historical assessment readability; no invented chronology; legacy/manual and empty cases covered.
- [ ] All current consumers and admin evidence readers verified, including Ratings integration; legacy paths still supported during approved cutover.
- [ ] No reattribution UI/job/request table or reconciliation/inference backfill added.

## 6. Slice 4C — Ratings scoring lifecycle

**Purpose:** Independently recover and reuse journal/profile judgments and composed assessments; normalise accepted score-set lifecycle to the same conventions as Registry.

**Relevant existing operations:** `JournalEvidenceJudge`, `ProfileEvidenceJudge`, `CheckJournalEvidence`, `CheckProfileEvidence`, `AssessRatingQualities`, `ScoreRatingQualities`, `RatingQualityScores`, `RatingQualityAssessment`, `Rating`, `RatingQuality`, existing reassessment requests. Current reuse extracts responses and lineage from latest applied assessment; current assessment and scores commit together, losing a successful journal result if later profile inference fails.

**Work:**

- Persist each valid journal/profile judgment independently of assessment and acceptance. Own compatibility and retrieval close to the producing operation; preserve question eligibility and complete validation. Use answer-level coverage and original provenance where applicable rather than copying previous provider-response collections. The journal/profile evidence services may still interpret distinct useful results; persist additional intermediate records only with a demonstrated independent boundary.
- Separate inference policy versions from composition and scoring policy versions. Keep journal support/competition/execution rules, profile use only where eligible, baseline and scoring semantics. Production examples: Brilliant baseline 2, journal reinforcement 5, profile reinforcement 3; preserve every other existing reaction and scoring rule.
- Make combined assessment independently persisted and idempotent over compatible input judgments and the composition policy. Record determinations and their source references; preserve exact per-answer lineage and distinguish not requested, deterministic no-evidence and valid negative evidence. Remove obsolete extraction, duplication, in-memory-only retry plumbing and technical session wrappers only where replaced by simpler owned operations and where validation/recovery/provenance is preserved.
- Recompute only the required inference when a new profile, changed journal or applicable policy changes. When a journal change alters unresolved qualities, reuse compatible profile answers even if from a different eligible batch; request missing answers only. Permit reuse across revisions of the same rating lineage only if verified compatible and lifecycle-safe; no unrelated rating/user pooling. Do not pretend a prior batch answered an unasked question. Preserve actual original source, not the new assessment ID.
- Adopt the same current/accepted/superseded set contract as Registry, preserving latest rating revision and chronological profile coverage rules, latest accepted scoring reads, quality definitions, applicable policy and revalidation checks under appropriate locks. Reuse an independently persisted assessment when scoring rules alone change; accept a distinct score set with correct scoring-policy provenance. Reassessment request/job semantics and recovery remain intact, including when accepted results trigger downstream state changes.
- Migrate/link existing ratings, score sets and assessments without altering historical scores or reissuing judgments. Existing per-assessment JSON that cannot safely be extracted into a reusable judgement remains legacy provenance. Account deletion/restore replay covers all new unaccepted judgments and assessments.

**Review and acceptance criteria:**

- [ ] Existing scoring cases across reactions, explicit/implicit sources, classification, profile coverage and previous assessment reuse produce identical scores.
- [ ] Journal succeeds and profile fails: journal judgment persisted; retry does not call journal Judge again; previous accepted scores remain. Profile succeeds then composition fails: both judgments retained. Acceptance failure: combined assessment retained; retry does not repeat inference or composition.
- [ ] New profile revision reuses compatible journal judgment, obtains only needed profile answers. Changed journal obtains applicable new journal evidence; profile answers reusable by coverage/compatibility, including unresolved-subset expansion/contraction. Test same-lineage resubmission, changed reaction/definitions, distinct user/film and unknown historical version rejection.
- [ ] Synthetic composition-policy change can recompose from compatible judgments, dispatching only if previously unavailable evidence becomes necessary. Scoring-only change creates new scores from existing assessment with no inference; prior score set retained. Inference-policy change invalidates only affected judgments.
- [ ] Deterministic no-notes/no-profile/no-eligible-quality paths continue to avoid inference and do not fabricate judgment records; valid zero/negative evidence does not imply no call.
- [ ] Current/empty/unaccepted/superseded cases and atomic whole-set acceptance tested; duplicate delivery/re-entry does not create multiple current sets or repeated downstream requests. Preserve score chronology and pending reassessment recovery under existing freshness rules; deletion or changed heads prevent inappropriate publication.
- [ ] Earlier accepted scores remain readable, recommendation and profile preference totals and activity comparisons unchanged; test real consumers before/after migration.
- [ ] Historic origin/answer lineage preserved. User isolation and deletion/restore replay verified for unaccepted and superseded judgement/assessment records as well as existing accepted history.
- [ ] Native RubyLLM event/usage correlation and metadata-only ActivityMonitoring preserved; repeated/reused evidence is not double counted as new inference.

## 7. Slice 4D — Glutton Profile synthesis lifecycle

**Purpose:** Recover a valid specialist generation independently of domain processing and publication, while preserving Profile revision history and transactional reassessment.

**Relevant existing operations:** `TasteProfileSpecialist`, `GenerateTasteProfile`, `RefreshTasteProfile`, `TasteProfileSynthesis`, `TasteProfileRevision`, `TasteProfile#publish_revision!`. Existing accepted synthesis carries parsed generation, historical evidence, summary, annotations and incremental basis; synthesis/revision/reassessment commit together.

**Work:**

- Implement the approved generation artefact boundary (prefer adapting existing useful record boundaries where feasible). Persist a structurally validated generation for the correct active owner, including compatible exact input/basis and policy, parsed profile, summary and conclusion/quote content needed for recovery. Keep RubyLLM native deferred context and configuration; preserve wire behaviour, `store: false` and model/settings. Do not introduce a second raw response archive.
- Own lookup/compatibility of generation at its producer. Resolve captured previous published revision, incremental input/evidence and required policy before reuse; protect against changed basis and inappropriate cross-owner reuse. Separate deterministic citation processing policy from inference policy if it governs a distinct persisted output. Determine whether processed synthesis merits independent persistence under the approved design; avoid duplicate narratives.
- Keep generation validity distinct from domain validation: narrative/summary requirements, ordered unique anchors, valid matching quotations and evidence across at least two distinct films, citation re-mapping to current IDs/offsets. A structurally valid result rejected by deterministic checks can support recovery after a correction, but cannot masquerade as accepted synthesis. Never retry an intrinsically invalid domain outcome indefinitely without a new eligible operation/changed applicable inputs or policy.
- Preserve unchanged evidence no-op, incremental evidence and retained citation remapping, full rebuild on applicable inference policy change, and deterministic clearing when insufficient evidence. No fake generated artefact for clearing. Preserve existing meaning of identical-text revisions/context-only changes; if compatibility and freshness differ, apply the reviewed 4A contract and document any approved behaviour change.
- Recheck owner, expected published revision, current evidence and applicable policy under lock before publication. Keep publication of revision, current state and reassessment request/enqueue transactionally consistent with existing normal recovery semantics. Previous accepted revision stays authoritative on failure. Do not re-enqueue on an already completed equivalent publication.
- Preserve summary/home readers, immutable revision history, citation integrity and incremental basis linkage, legacy synthesis consumers and account deletion/restore replay for unpublished content. Initial empty unchanged state must not unnecessarily create a profile.

**Review and acceptance criteria:**

- [ ] Existing initial, unchanged, incremental and deterministic clearing paths match previously verified behaviour, including unchanged notification/inference counts, summary, narrative, citation offsets/IDs and retained previous revision/synthesis.
- [ ] Generation succeeds then citation processing fails: structurally valid generation retained; corrected compatible processing can recover without inference. Failure after processing, revision insert or enqueue: independently persisted upstream work survives, previous revision remains current, no partial authoritative state; retry can publish exactly once at domain level.
- [ ] Stale owner/evidence/head/policy and invalid citations never publish; owner deletion during inference cannot create orphan/private artefacts. Same-text/changed-rating-reference and context-only changes conform to the approved compatibility/freshness contract.
- [ ] Incremental reuse requires correct prior basis + actual evidence + policy; changed inference policy obtains new result without wrong incremental basis; processing-only correction reuses compatible generation. Wrong/incomplete/invalid inference input/output never becomes reusable valid evidence.
- [ ] Deterministically cleared profile has correct non-inference provenance; model-returned valid no-pattern result retains its actual generation provenance.
- [ ] Published history, Home summary, profile views, Ratings reassessment and deletion/restore replay all preserved; no additional raw data copies or content outside authorised storage.
- [ ] Native request/response contract, operational trace correlation, zero automatic RubyLLM retries and content-free log/span assertions remain consistent with migration closeout.

## 8. Slice 4E — Cross-workload verification and closeout

**Purpose:** Prove the complete convention and close original Increments 4 and 5. Do not bundle new feature work.

- Audit ownership across all three workloads: operation produces or retrieves its own compatible artefact; independently persisted valid content survives downstream failure; consumers do not manage cache lookup, provider details or upstream policy compatibility; accepted sets/heads are authoritative and historical versions are retained.
- Audit policy version authority and inference/interpretation separation, legacy provenance and currentness, answer coverage, exact input relationships, concurrency, locks, normal jobs and idempotent publication. Identify justified domain differences; no generic abstraction for superficially similar code.
- Run cross-domain regressions: Registry current set feeds Ratings; profile publication requests Ratings reassessment; unaffected inference is reused; recommendation, activity, UI and admin reads remain as intended. No implicit reattribution from new history or profile changes.
- Audit after cutovers for obsolete JSON duplication/writers/readers, provider-specific domain logic, direct OpenTelemetry, stale Foundation/Langfuse references, privacy/deletion/restore replay and migration compatibility. Remove obsolete paths only when evidence and rollback plan support it; note deferred cleanup.
- Perform full local/repository CI, migration rehearsal and synthetic normal-path verification on the reviewed revision. Compare representative pre/post data counts and current visible state, old records and lineage. Document actual results and any gaps.
- Update implementation plan, architecture standardisation, maintainer reference, relevant domain lifecycle/conventions, reconciliation guidance and Film Analysis proposal. Record decisions, concrete models/input contracts, policy mapping, acceptance rules, examples and operational recovery. Keep original closeout and historical evidence intact. Mark 4/5 complete only when every slice's applicable checks and approved verification gates are satisfied.
- If hosted verification is warranted, propose minimal scenarios with explicit inference plan/expected cost, synthetic isolation, credential-safe preflight, expected state/telemetry, teardown and limitations. Separate approval required for paid inference, production merge/deployment, migration/operational actions and reconciliation. No new live call simply because this is a persistence refactor; existing live 3C verification is not invalidated by assumption.

**Gate:** A final decision-to-evidence matrix proves the five decisions across applicable workloads. No open functional or integrity regression, unexplained legacy migration/compatibility gap or undocumented failure path. Any residual limitations explicitly accepted by maintainer. Keep evaluation (6) and Film Analysis (7) next and independent.

## 9. Common slice PR review checklist

Every implementation PR includes the following, even if a criterion is not applicable (state why).

| Area | Required evidence |
| --- | --- |
| Scope | Slice identifier, base revision, task record, D1–D5 mapping, explicit exclusions and intentional differences |
| Architecture | Before/after service and artefact flow; concrete responsibilities; why each new model/service/file is necessary; code removed; no unnecessary abstraction |
| Compatibility | Input and policy/version matrix; known/unknown history, partial coverage and no-op rules; compatible retry/reconstruction uses no unnecessary calls |
| Persistence | Exact transaction boundaries, failure injection, rollback and idempotent re-entry; no new inference ledger; independently retained useful work |
| Acceptance | Complete set/current-head selection, empty/unaccepted/history, atomicity/locking, no stale/duplicate application; consumers read only accepted state |
| Data changes | Schema and migration diff, legacy case inventory, populated rehearsal counts and invariants, overlapping web/worker and rollback plan |
| Behaviour | Existing focused tests plus new meaningful scenarios; actual current/history outputs before and after; no changes to inference/domain behaviour unless approved |
| Security/privacy | Owner/authorization checks, new private content retention, account deletion and restore replay, sampled logs/spans/job errors; no provider payload or credential capture |
| Operations | Existing RubyLLM lifecycle/usage and ActivityMonitoring; no unexpected work, inference, reconciliation or changed rollout contracts |
| Verification | Commands, tests/assertions and CI links, exact reviewed commit, failures or limitations and approved follow-ups |
| Merge gate | Draft PR for maintainer review; green required checks; all slice criteria addressed; no auto-merge/deploy; identify next slice only |

Use normal Rails tests and fixtures, native/provider stubs and existing harnesses, rather than creating a general evaluation or live-test platform. Include tests capable of failing if an implementation accidentally dispatches inference instead of reusing an artefact, persists malformed results, changes accepted history or leaks private evidence. No policy fixture changes that alter actual production configurations.

For each claimed criterion provide a test name, relevant source/migration location, or concrete verification result. "CI passed" alone is not evidence for an architectural requirement. On review, trace all changed paths, not only new classes. Resolve findings and re-review final head SHA before merge.

## 10. Future Film Analysis guardrails (not implementation scope)

Preserve the existing proposed 11 specialist responsibilities and separate review stages; validate the same submission contract for Codex-assisted and RubyLLM-backed work. Establish role, film/cut and evidence scope, exact dependency versions, policy, source/rights and executor provenance where applicable. Store validated observations, curated evidence, specialist submissions, composed analyses, plans, editorial findings/approvals and business publications at meaningful boundaries. Do not blindly persist every transformation.

An approved observation about a door locking may support story causality, loss of character agency and an encounter. Correction of its sound description should allow unaffected dependent work to stand where dependency identity proves compatibility; otherwise conservatively reconstruct. A render error should not erase approved knowledge or draft artefacts. A revised composition/presentation may use unchanged accepted knowledge. An approved older submission is not approval of a regenerated version. Use exact revision links, not current mutable pointers masquerading as historical inputs.

Film Analysis owns its dependency contracts, review and publication. Native RubyLLM owns technical inference. Shared mechanics are introduced only when demonstrated by the implementing workflow. No Foundation attempt ledger requirement or generic DAG engine. Private journals are outside this pipeline; preserve source licensing, authorised evidence and historical source qualifications.

Retain the original validation sequence: independently rebuild Zombieland, World War Z, Annihilation and a genuinely unfamiliar fourth film verified against experiment inventories. Only after all four pass may the 50-film validation pool proceed. Registry's potential JEV attribution experiment and later attribution policies (including defining scorable versus additional unscorable qualities) are distinct, not part of current quality attribution or this implementation plan. No pilot inference without separate approval.

## 11. Decision traceability at completion

| Decision | Primary implementation slices | Completion evidence |
| --- | --- | --- |
| D1 Meaningful artefacts | 4B, 4C, 4D | Valid inference persisted and reused independently; Registry/Ratings assessments independently useful; Profile justified generation/synthesis boundary |
| D2 Idempotent ownership/compatibility | 4A, 4B, 4C, 4D | Policy/input matrix and failure/reuse tests, per-answer coverage, no consumer cache logic, no inferred historical compatibility |
| D3 Acceptance/supersession | 4B, 4C, 4D | Current vs historical/unaccepted state, coherent sets, atomic replacement/freshness, history and current-state migration |
| D4 Transactions/recovery | 4B, 4C, 4D | Earlier valid work persists after later inference/processing/write failure, retry avoids redundant inference, transactional business acceptance |
| D5 Film Analysis extension | 4A, 4E | Roadmap and future contracts aligned with same principles; no speculative shared framework or pilot implementation |

## 12. Reference material

Use current repository versions when beginning each slice:

- `docs/tasks/ai_artefact_boundaries.md` — exploratory inventory, reviewed at `5e9e4fea`; its conservative recommendations preceded these five decisions and are superseded where they conflict.
- `docs/ai_architecture_standardisation.md` — original roadmap and forward-only policy contract; update active requirements.
- `docs/ai_maintainer_reference.md` — completed RubyLLM migration and operational verification.
- `docs/implementation_plan.md` — task sequencing.
- `docs/ai_model_services_design.md` — existing domain/service responsibilities.
- `docs/assessment_reruns.md` — applicability and reconciliation.
- `docs/film_quality_requirements.md` — Registry semantics.
- `docs/film_analysis_proposal.md` — hybrid role contracts, canonical knowledge and briefs, pilot and rollout.
- `docs/product_brief.md` — account/privacy requirements.
- `docs/task_template.md` and repository guidance — owning task records and normal release process.

The specification records the maintainer decisions. The [Slice 4A review](ai_artefact_cutover_design.md) verifies the baseline and records the technical decisions pending approval before implementation.
