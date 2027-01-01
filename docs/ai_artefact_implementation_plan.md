# Glutton — AI artefact persistence and lifecycle implementation plan

**Status** Complete. The maintainer accepted Slices 4A–4E and the verification evidence for original Increments 4 and 5. [Production closeout](#production-verification) · [Decision matrix](#11-decision-traceability-at-completion)

The delivery instructions and gates below preserve the approved baseline for completed work through 4E. Increment 6 is next and Increment 7 remains separate.

**Scope:** Registry film quality attribution, Ratings quality scoring and Glutton Profile synthesis  
**Baseline:** RubyLLM migration complete through Increment 3C; retirement deployed at `99ca8021`; closeout PR #225 merged. Exploratory report reviewed repository state at `5e9e4fea`. The Slice 4A source inventory used `c6e6c07e` (#225), with the same tree as the exploratory baseline. Final verification incorporates the dependency maintenance merged in #227.

## 1. Objective and delivery agreement

Normalise the existing AI workloads around independently meaningful, reusable domain artefacts. A successful inference must not be needlessly repeated because an assessment, a later inference or business acceptance failed. Changing a downstream policy should permit reconstruction from compatible upstream work. Previous accepted business state and its provenance must remain available after replacement.

This is a continuation of the completed RubyLLM migration, not a second AI framework migration. The five maintainer decisions in this document supersede conflicting recommendations in the exploratory report and older architecture plans.

Deliver one reviewable PR at a time, against the latest merged main. Every slice must be independently safe, tested and suitable for merge. Do not begin the next slice until the preceding slice has been reviewed and merged. Do not merge or deploy autonomously. Report material design choices and deviations before implementing them. If a slice is too large to review or cannot safely be deployed as one unit, propose a smaller staged cutover with explicit invariants and obtain agreement. No slice may leave an unfinished behavioural change dependent on a later PR.

Use the existing task template and update the relevant working record, architecture documentation, implementation plan and maintainer reference in the owning slice. The specification is the review baseline; keep changes to it explicit rather than silently changing the target to match implementation.

### 1.1 Scope and numbering

The original Increment 4 (domain assessment, synthesis and acceptance) and Increment 5 (accepted-state versioning and provenance) overlap under the agreed lifecycle. Implement them together by owning workload, rather than refactoring all three persistence boundaries and then revisiting them all for accepted-state versioning.

Agreed delivery sequence.

- **4A — Contract, inventory and cutover design** (documentation and investigation only).
- **4B — Registry attribution lifecycle.**
- **4C — Ratings scoring lifecycle.**
- **4D — Glutton Profile synthesis lifecycle and Registry/Ratings naming normalisation.**
- **4E — Cross-workload verification and closeout** of original Increments 4 and 5.

Keep 6 (conventional AI evaluations) and 7 (Film Analysis) separate. Film reattribution, editorial workflow, Film Analysis and evaluation infrastructure remain later work. The slices preserve ordinary scheduled and requested entry points and update authorised reconciliation eligibility. Migration and deployment initiate no reconciliation or inference.

## 2. The five agreed decisions (normative)

### D1 — Artefacts define useful boundaries

| Layer | Responsibility |
| --- | --- |
| Evidence | Provide relevant domain information. |
| Inference | Obtain model-produced domain artefacts. |
| Interpretation | Apply deterministic domain policies to inference artefacts. |
| Business | Produce and accept authoritative business artefacts. |

![Concentric circles from Evidence at the centre through Inference, Interpretation and Business, with Orchestration as the public surface outside them](images/ai_artefact_layers.png)

The circles show artefact dependencies. During an explicit workflow request, relevant incompatibility propagates outward from the deepest affected dependency. Service calls follow the capability’s explicit orchestration, including conditional branches and scoped coordination. Reads of authoritative state and creation of intermediate records initiate no production workflow. [Workload call diagrams](ai_artefact_cutover_design.md#explicit-orchestration)

Architectural layers describe the kind of work. Service names describe operations. Persisted artefact names describe domain results. Native RubyLLM Judges and Agents keep their specialist names and own the model interaction. Their meaningful outputs live in separate domain-owned ActiveRecord records.

Apply [validity, compatibility and acceptance](ai_architecture_standardisation.md#validity-compatibility-and-acceptance) independently. A producer enforces its whole policy before persisting success, then decides whether that result fits later work when invoked. A consumer trusts that contract and enforces its own requirements. Persistence establishes validity alone. Keep failed execution attempts operational. Store each independently useful contribution with sufficient lineage, delegating reads to immutable dependencies. Registry selection and Ratings composition warrant persisted assessments. Profile citation projection is cheap to repeat and only publication consumes it. Deterministic paths can skip inference.

### D2 — Idempotent ownership and compatible reuse

Validate complete answers before persistence. On reuse compare the required question groups and policy without repeating probability validation. Preserve complete Profile evidence snapshots even across incremental calls. Each captures its own historical context and supports independent reconstruction.

Every independently persisted artefact has an owning operation responsible for compatible retrieval, production, validation and persistence. The public orchestrator admits a request, resolves dependencies in domain order, passes resolved inputs to consuming operations, and returns the resulting business artefact. Orchestration sits outside the producing layers and needs no persisted result of its own. Each producer receives its required inputs before checking compatibility. Consumers use the returned artefact regardless of how it was obtained.

Only successful results become artefacts. Each producer guarantees its own contract before commit. Inference enforces its full specialist contract. Interpretation owns any additional domain decisions. Business acceptance verifies live eligibility, policies and complete membership. Consumers trust committed results and check applicability to their inputs. Never replay upstream validation on lookup or acceptance, duplicate an algorithm to validate its own output, clamp invalid inputs or substitute missing answers. Surface violations explicitly and correct the producer. Preserve storage constraints, lineage checks and safeguards for retained business history.

Keep evidence acquisition with domain models or focused queries. The orchestrator requests and passes snapshots. Acceptance independently refreshes them under the necessary locks. Reading authoritative evidence needs no new artefact.

Use explicit input contracts for dependencies, scoped queries for evidence and ordinary Ruby composition. Distinguish required dependencies, conditional dependencies and contextual inputs used only when producing new work. An orchestrator can delegate policy-bearing sequencing to the responsible operation. Ratings assessment owns journal precedence and decides which unresolved qualities are eligible for Profile judgments. Keep eligibility there while making each evidence call and its inputs visible.

Admission checks authorisation and genuine domain eligibility. An admitted request gives each applicable producer a chance to resolve its output even when upstream policy is unchanged. Preserve sufficient-evidence, zero-coverage, chronology and deterministic no-op rules. Ratings has no compatibility shortcut at admission. Expose public capabilities in their existing domain areas and colocate their internals beneath the public service. Use a scoped shared directory for demonstrated peer reuse, or keep subordinate work in its dominant capability. Shared reads use explicit domain interfaces and authoritative state. Keep composition in ordinary Ruby with domain-owned contracts.

An operation's compatibility is a function of its relevant inputs, effective policy/version and required result coverage. It is separate from eligibility to accept current business state. Reuse is independent of previous downstream success. A consumer references the identity of its dependencies, not their implementation, provider or compatibility algorithm.

- Use exact references to immutable inputs where sufficient; capture relevant mutable input values where necessary. Evidence identity alone is insufficient if material fields can change without changing identity.
- **Incremental processing stays within one inference policy.** The producing operation resolves compatible work before preparing a request. On a miss it may use earlier conclusions only when the underlying inference satisfies the active policy, model and evidence requirements. Otherwise reconstruct from all currently eligible evidence. This applies independently to each specialist. A different head ID, interpretation or acceptance policy alone leaves inference compatibility unchanged. External actions and authorised reconciliation admit work. Deployment never initiates it.
- Every effective inference policy change requires a new forward-only version. Existing policies are already versioned; make version identifiers authoritative under that contract, not a new versioning system. Restoring earlier behaviour requires a new version. Preserve recorded historical snapshots and explicitly unknown version/provenance; do not infer equivalence from a missing version or label legacy work as newly produced.
- Policy ownership is independent of file layout. Judges and Agents own native settings. Specialists own inference instructions, questions and schemas. Deterministic rules belong to the operation producing the interpretation. Mutable domain data stays with its models. Prefer Ruby declarations for small policies and colocated assets where size or complexity warrants them. Moving an unchanged policy does not bump its version. These rules apply through 4C–4E and Film Analysis.
- Separate inference configuration (model, prompt/questions, output contract and effective inference settings) from deterministic selection, composition, scoring and synthesis-processing policies wherever they independently determine persisted results. Version changes to effective artefact-producing rules, not mere refactoring. A scoring-only change preserves compatible assessments and judgments.
- Preserve applicability and coverage rules. Identical versions do not make different evidence, question definitions, answer IDs, models outside the effective contract or users interchangeable. Compare relevant mutable inputs and question identity; replace redundant policy-content comparisons only when version discipline and historical compatibility establish safety.
- Support reuse at useful granularity: a native judgment batch is a natural persisted artefact; individual validated answers may be reused when their exact question/evidence/policy scope permits. Queryable columns and indexes should follow concrete lookups and integrity constraints, not a generic fingerprinting scheme.
- Keep lookups deterministic where multiple compatible artefacts exist; do not aggregate contradictory generations or accidentally oscillate between accepted states. Preserve existing concurrency controls; ordinary idempotency is not an exactly-once external inference guarantee. Do not reintroduce attempt admission/reservations to close that residual window.
- Do not automatically regenerate or adopt new historical results because a policy is deployed. Existing reconciliation remains explicitly authorised and scoped. An explicit repeat of an eligible operation uses the current compatibility contract. Authorised reconciliation can scope to an inference, interpretation or business policy change using read-only population and applicability queries. The normal jobs resolve dependencies without reimplementing producer compatibility in the enqueuer. Intentional reruns under the same policy remain future operational work.

### D3 — Acceptance and supersession

A consumer accepts an input by successfully using it to produce or publish its own result. Rejection or failure leaves the producer’s valid work available for compatible reuse. For business acceptance the public capability calls a distinct operation. It owns acceptance eligibility, currentness, duplicate and stale handling, publication and business effects. The owning model retains its mutations and invariants. Authority is established through that acceptance contract.

The maintainer approved `Registry::FilmQualitySet` and `Ratings::RatingQualitySet` with explicit current pointers. They share authority, atomic replacement and history rules. Each domain determines which evidence its accepted outputs require.

- Distinguish an artefact that was produced, an artefact that was accepted and an artefact that is current. Neither the highest assessment ID nor row existence alone establishes authority. A complete accepted empty set must be representable distinctly from absence of assessment or acceptance. Preserve the existing initial-assignment behaviour unless the maintainer explicitly agrees a change to empty-result admission.
- Give a coherent accepted set an identity and provenance. If the same assessment can produce different business artefacts under different scoring/acceptance rules, the accepted set must distinguish those outputs; grouping by assessment ID alone may be insufficient. Choose the simplest compatible representation with enforceable relationships. Avoid a generic lifecycle superclass or shared acceptance engine.
- Under the owning lock/transaction, recheck the current head, input freshness, applicable policy and domain admission/coverage rules against the candidate and captured acceptance context; reject stale or invalid work without disrupting previous accepted state. Use exact accepted dependency versions where applicable. Idempotent re-entry must not append duplicate authoritative sets or repeatedly enqueue downstream work.
- Preserve meaningful history, privacy and current reads. Keep catalogue, recommendation, rating and admin queries current-aware. Never invent origins, dates, prior sets, policy versions or approval history.
- Extend Registry storage now to support future replacement, but retain initial-only public/service admission. No reassessment requests table, automatic reattribution, reattribution command/job, new UI or historical reassignment in this increment. Exercise replacement invariants through model/domain tests, not a new operational workflow.
- Profile already has immutable revisions and a current revision convention. Preserve these and transactional publication. No reason to force it into the same physical table layout as quality sets.

### D4 — Persistence and transaction boundaries

Registry and Ratings use the same sequence: independently persist each useful validated judgment required by an assessment, independently persist the compatible assessment referencing its inputs, and atomically accept the complete business artefact set.

A later inference or transaction failure cannot roll back an earlier committed inference or assessment. A failed database write of an inference cannot guarantee recovery of the provider response; accept that narrow interruption window rather than add generic delivery infrastructure. Do not hold a database write transaction open across inference. Recheck freshness at acceptance, not solely before dispatch.

For Profile, commit `TasteProfileInference` after checking the full specialist contract. The maintainer approved non-persistent `BuildTasteProfileSynthesis` after reviewing the [transformation inventory](ai_artefact_cutover_design.md#profile-inference-synthesis-and-publication). Recompute the projection on retry from compatible inference. Publish `TasteProfileRevision`, its scoring request and enqueue atomically.

Do not add a shared checkpoint service, transactional inference wrapper, provider-dependent domain branch, generic execution ledger or new durable attempt/content capture. Retain native RubyLLM configuration, context binding, transport, usage and instrumentation, and intent-oriented ActivityMonitoring. An artefact's provenance is not a second accounting ledger. Technical failures remain diagnosable using existing operational paths.

### D5 — Film Analysis extends the same conventions

A Film Analysis artefact may come from a Codex-assisted role, RubyLLM specialist, deterministic transformation or human contribution. Consumers depend on validated domain content and exact input/policy versions, not the acquisition mechanism. Submissions, curated knowledge, specialist analysis, editorial plans/review and published briefs have independently meaningful lifecycles. A valid submission survives failed synthesis, editorial rejection and publication failure. Reuse it when source material, dependencies and specialist policy match. Approval applies to the exact version reviewed.

Design the existing workloads for these conventions, not hypothetical shared infrastructure. Film Analysis can expose several public capabilities with colocated operations. Resolve shared evidence and pass compatible versioned contributions explicitly to specialists and editorial operations. Selective recovery follows those same dependencies. Design intake, evidence models, role contracts, dependency identity, review, knowledge/brief lineage and scheduling in Increment 7. Start with meaningful artefact-level dependencies; refine granularity only when useful. Keep private journal evidence outside that pipeline. Registry remains responsible for any future use of authorised film knowledge for quality attribution.

## 3. Cross-cutting implementation requirements

### 3.1 Preserve existing behaviour

- Preserve the established domain semantics, inference prompts/schema/model/parameters, policy versions and current UI output unless an explicitly agreed change is documented. Split policy ownership without changing inference semantics or inventing a new interpretation for old records.
- Maintain RubyLLM 2.2.3 native Agent/Judge usage and deferred runtime context where required; do not undo the migration with wrappers, prepends, custom adapters, transport patches or direct provider SDKs. Retain technical response integrity and domain validation, refusal/malformed-output handling and distinction between technical failure and domain rejection.
- Preserve Registry threshold/category limits, Ratings journal precedence and scoring weights, Profile incremental synthesis and citation remapping, and existing no-inference paths.
- New code must not write to retired Foundation execution/attempt/content tables, revive Langfuse or duplicate usage/cost accounting. Historical Foundation records remain intact with existing deletion rules. Unknown costs remain unknown. Reuse should not be reported as a new inference.
- Keep ActivityMonitoring semantic invocation methods and metadata-only traces; application code does not call OpenTelemetry directly. Inspect logs, spans, job error paths and admin readers for exposure introduced by new persisted content.

### 3.2 Data model and provenance

Specify concrete models, keys, relationships, validations and indexes before each migration. Prefer domain-owned ActiveRecord records and normal associations. Capture enough protected input provenance and validated result to reconstruct downstream artefacts; no wholesale raw-response archive or duplicated journal/profile copies where durable references suffice. Preserve historically required evidence snapshots, citations and source rights. Validate that references belong to the same domain owner and applicable inputs; historical records must not be silently relabelled or rewritten to reflect a new policy.

A stable business entity owns the artefacts produced in service of it. Artefact lineage identifies exact upstream dependencies and may serve several accepted revisions. A revision records a successful business acceptance. Earlier accepted revisions and meaningful unaccepted artefacts remain available under the owning lifecycle. For example, a viewer’s `TasteProfile` owns its inferences and revisions and may exist before the first publication. Consumers determine availability from the authoritative revision. An initially empty unchanged Profile needs no record. Apply stable ownership to Registry, Ratings and future Film Analysis using each domain’s own storage and acceptance rules.

### Retention and documentation for 4B–4E

The revised retention decision supersedes blanket preservation of embedded judgments in the 4A inventory. Preserve business artefacts and history, and independently useful new inferences and interpretations, including valid unapplied work. Derive ownership, provenance and values through immutable dependencies. Document each repeated key or value and the integrity, performance or distinct historical input it protects. Prefer a single final representation.

Inventory readers, database rules, pending work, deletion and restore paths. Keep the original processing data until the owning slice proves equivalent business state and recovery readiness. Then retire obsolete rows, fields and readers within the approved boundary. Resolve uncertain dependencies with the maintainer first. No blanket purge of Foundation, job history or another domain. Never reconstruct missing provenance, convert embedded judgments into new batches or run replacement inference for migration. Missing lineage alone cannot trigger work. Only subsequent eligible operations can incur fresh inference.

Each owning slice for Registry, Ratings and Glutton Profile, and later Film Analysis, maintains the lifecycle Mermaid views. Show layers with calls distinguished from dependencies, the public call sequence with supplied inputs and commits, execution and recovery with admission, failures and eligible retries, and physical relationships with optionality and authority. Validate renders against code and migrations. See the [Registry example](ai_artefact_cutover_design.md#registry-film-quality-attribution).

### 3.3 Privacy, retention and deletion

Registry content retains source/licensing and catalogue ownership constraints. Ratings and Profile content is private and associated with the owning user/account, rating lineage or profile; no cross-user reuse. If reuse across revisions of the same rating is safe, preserve exact origin and verify ownership, film, reaction, evidence/question applicability and deletion behaviour. Avoid depending on an input row that may legitimately disappear unless lifecycle and history constraints establish that reference is safe.

Preserve account deletion and restore replay coverage for all new records and derived/copy content, including unaccepted artefacts, detached historical entries and never-published Profile inferences. Handle owner deletion during inference without leaving orphan/private artefacts behind. Preserve legitimate historical accepted content under existing rules; do not introduce a new retention schedule or broad data collection. No private evidence, generated content, provider payloads or credentials in operational traces/logs. New artefacts must be accessible only through existing authorised domain/admin paths.

### 3.4 Safe migrations and releases

Classify each release under [production schema changes](development.md#production-schema-changes). Follow the coordinated convention for incompatible changes. Inventory data volume, actual constraints, direct SQL/queries, old job payloads, web/worker overlap, supported rollback and current consumers. Use an isolated local restore to prove migration and recovery against representative data before release, including legacy/manual/unlinked associations, failed/unapplied assessments, prior ratings and profile revisions. Make baseline observation distinct from historical acceptance time.

Prefer additive/compatible changes and an explicit cutover. If old and new code cannot safely coexist, propose deployment sequencing or split expand/backfill/cutover/contract work into independently reviewed PRs. No quiet destructive migrations or backfills that change the current visible result, trigger reassessment, or require new inference. Verify migration idempotency where applicable, database integrity, current membership/scores/revision equality and old histories before and after. Report limitations and rollback strategy; no actual production migration or release without approval.

### 3.5 Work management and recovery

| Concern | Owner |
| --- | --- |
| Outstanding business work | Domain requests where the capability needs a durable obligation. |
| Scheduling and execution attempts | GoodJob. |
| Artefact compatibility and persistence | Producing operations. |
| Business acceptance and supersession | Owning domain. |
| Operational visibility | ActivityMonitoring. |

Schedule one GoodJob job per independently retryable operation by default. A bulk scheduler can submit many individual jobs. A job exposes its own technical failure and preserves expected business outcomes. Use operational telemetry and safe errors for failed attempts. A failure leaves earlier committed results intact and creates no failure artefact.

A request persists an obligation. One request can span multiple executions, which resolve the same compatible persisted artefacts after an interruption. Preserve the scheduled dispatcher, job concurrency and retries, request generations, supersession and acknowledgement, and existing operator entry points. Acknowledge the captured Profile refresh generation after successful publication or a valid no-op. Preserve Ratings’ scoring request and its revision-scoped completion. Explicitly reconciled policy-only Profile work lives in GoodJob and can proceed without a journal request. It must respect any journal request the job actually captures.

Each capability defines admission, completion and recovery through its existing external entry points. Missing downstream work alone never schedules an execution. Reuse existing requests where required and keep execution history in GoodJob. Use no new generic request, execution, state machine or attempt ledger. [Workload contracts and recovery examples](ai_artefact_cutover_design.md#work-management-and-recovery)

## 4. Slice 4A — Contract, inventory and cutover design

**Purpose:** Establish a reviewable implementation design against current repository evidence before changing application schemas or services.

**Work:**

1. Read current main, AGENTS.md, domain guidance, task template, exploratory source inventory, AI architecture/maintainer/implementation plan, reconciliation guide, model/schema/migrations and critical tests. Confirm that prior migration closeout is unmodified. Trace actual source paths and entry points.
2. Inventory each existing artefact and its producer, caller, persisted form, readers, policy ownership, input scope, compatibility predicate, acceptance lock and transaction, failure path, historical/deletion/restore semantics. Identify all consumers of film qualities and rating qualities (including SQL, jobs, admin, views, recommendations, scores, activity and reconciliation).
3. Propose a concrete cross-domain quality-set lifecycle and identity, including same-assessment/different-output cases, current/empty/unaccepted/superseded semantics, how legacy/manual associations migrate, and how current read paths stay correct. Prefer existing models and relationships; demonstrate why a new record/column is necessary if proposed. Confirm whether Registry and Ratings can use analogous normal Rails associations without coupling.
4. Define per-operation compatibility and policy ownership. Inventory all existing versioned configurations and effective deterministic rules. Explicitly resolve policy version mapping, treatment of historical unknowns and content comparison removals. Include Registry source/vocabulary freshness, Ratings relevant Profile freshness and latest rating guard, profile evidence compatibility vs current-head checks, Profile note grouping/context/remapping and publication policy freshness. Preserve current domain policy unless a difference is specifically approved; surface any genuine ambiguity for decision.
5. Propose judgement storage and answer-level reuse model, including batch identity, deterministic selection, per-answer lineage, compatibility across rating revisions and account deletion. Show representative before/after data and service call diagrams. Specify the Profile inference, synthesis and publication contracts. Show why each has its own persistence boundary and how evidence equivalence differs from historical production provenance.
6. Produce concrete per-slice schema/data migration and deployment designs, including representative query/invariant checks, compatibility between intermediate slices, live verification recommendations (if any) and rollback. Identify removable code paths and legacy readers.
7. Update roadmap to mark completed 1–3C and agreed 4A–4E covering 4 and 5; keep 6/7 pending. Remove stale technical ledger/attempt requirements and obsolete execution wording from active architecture/Film Analysis/reconciliation guidance while keeping historical records of decisions intact.

**Gate:** Documentation-only draft PR. No app/schema changes, backfills, paid inference or deployment. Link actual repository evidence, identify all decisions that require maintainer approval (including physical schema and release evidence, while recording approved set identity, empty behaviour, policy mapping and currentness). Demonstrate that each later slice is safe to merge independently. Run repository documentation checks and CI as applicable. No implementation until design review is complete.

The [Slice 4A cutover design](ai_artefact_cutover_design.md) records repository evidence, proposed schema and policies, migration checks and the approved decisions and implementation checks for the owning slices.

## 5. Slice 4B — Registry attribution lifecycle

**Implementation status** Deployed on 30 December 2026. See the [Registry lifecycle](film_quality_requirements.md#film-quality-assessment-evidence) and [production verification](operations/registry_attribution_cutover.md#production-outcome). The approval criteria below remain the review baseline.

**Purpose:** Normalise the simplest judgment → assessment → accepted set path and establish Registry's supersession foundations.

**Relevant existing operations:** `FilmQualityJudge`, `AssessInitialFilmQualities`, `AssignInitialFilmQualities`, `Film#apply_initial_qualities!`, `FilmQualityAssessment`, `FilmQuality`. Confirm namespaces and actual callers. Existing selection: support descending then ID ascending, inclusive minimum 0.60 and category ceilings. Existing assignment persists a proposal before a separate freshness-checked application.

**Work:**

- Dispatch `AssignInitialFilmQualitiesJob` with one `film_id:` per job. Keep synchronous bounded catalogue loading separate. Use `CaptureQualityVocabulary` for initial projection and locked reacquisition. Follow the [payload transition](operations/registry_attribution_cutover.md#assignment-job-transition).
- Introduce the approved independent judgment representation and owning operation. Persist complete validated probability results and relevant input/question identity/mutable definitions/policy/provenance before selection. Native Judge owns its inference configuration; interpretation belongs to domain operations. Reuse a compatible judgment independent of whether any assessment was applied.
- Make selection policy independent of inference policy and version it under the agreed contract. The capability passes a resolved judgment and selection evidence to the assessment service, which persists or reuses a compatible assessment with selection decisions and sufficient provenance to derive selected IDs. Reject malformed decisions, including unknown reasons, before persistence. Reference judgments rather than copy provider responses repeatedly. Distinguish unavailable baseline evidence from generated support in admin.
- Observe one current set per film with accepted members including manual and mixed origins. Preserve exact member identities. After verification retire legacy assessments, embedded evidence and member owner/origin columns. Distinguish empty from unassigned. Catalogue-wide reattribution will require an explicit trigger with Film Analysis evidence and revised vocabulary in future work.
- Update the owning film model and all current consumers to select only the current accepted set. Preserve catalogue filtering, recommendation inputs, Ratings quality definition capture, admin inspection and current membership. Supersession and replacement invariants must be enforceable and testable without adding reattribution functionality.
- Have AcceptInitialFilmQualities coordinate initial-only checks, source and vocabulary locks, freshness and atomic acceptance through the film model. Keep the public capability and job paths, with internals colocated. Verify its existing result consumers and zero-selection warnings when introducing the accepted-set result. Rejected/stale work must not alter accepted state. No automatic new Registry qualification, quality model or policy behaviour.

**Review and acceptance criteria (provider stubs/no paid inference):**

- [ ] Existing initial attribution yields the same qualities, ranking, threshold boundary/tie and category-cap outcomes.
- [ ] Identical eligible operation retrieves the same compatible judgment and assessment; no extra provider dispatch or duplicate acceptance.
- [ ] A threshold/cap-only change in a synthetic test reuses compatible probabilities and yields a fresh compatible assessment; no new inference. Changed question/source/definition/coverage/inference-policy cases are not reused. Do not change the production threshold to test this.
- [ ] Inject selection failure after successful judgment persistence and rerun through the normal assignment job or operator entry point without repeating inference. Inject application failure after assessment persistence; retry reuses assessment. Previous authoritative set stays unchanged.
- [ ] Missing, malformed, wrong-model, incomplete or out-of-range results fail the individual job with no new judgment, assessment or accepted set. A zero-match assessment finishes successfully without a set.
- [ ] Concurrent/manual intervening assignment and stale source/vocabulary/policy preserve current state; invalid provenance links rejected.
- [ ] Tests distinguish never accepted, completed unapplied, accepted empty (where allowed), current and superseded; atomic replacement contract does not mix sets or erase history. Existing initial workflow remains initial-only.
- [ ] Compare membership identities, film coverage and observed heads before and after retirement. Prove manual, mixed, absent and unapplied cases and a recovery path. No inferred history.
- [ ] Verify all consumers including Ratings and the snapshot. Admin shows baseline evidence as unavailable and generated evidence through the set.
- [ ] No reattribution UI/job/request table or reconciliation/inference backfill added.

## 6. Slice 4C — Ratings scoring lifecycle

**Purpose:** Independently recover and reuse journal/profile judgments and composed assessments; normalise accepted score-set lifecycle to the same conventions as Registry.

**Status** Deployed on 31 December 2026. The separately authorised [production cutover](operations/ratings_scoring_cutover.md#production-outcome) preserved all accepted groups and retired obsolete processing. The owner's 4C decision supersedes earlier proposals on definition authority, processing retention, admission and Profile tracking. [Six lifecycle views and contracts](ai_artefact_cutover_design.md#ratings-quality-scoring) · [Scoring rules](ratings_scoring_design.md) · [Runbook](operations/ratings_scoring_cutover.md)

- Follow Registry 4B's explicit orchestration, successful-only commits, producer-owned compatibility and validation, and aggregate-owned atomic mutation. Keep native RubyLLM, semantic ActivityMonitoring, metadata-only usage and original question/model contracts. No generic execution state, response archives, provider adapters or new request lifecycle.
- ScoreRatingQualities resolves active ownership, the current rating, Registry membership and mutable definitions, published Profile and policies. No catalogue trigger, maintained-content revision models or historical input substitution. Every eligible invocation reaches each applicable producer. The no-qualities outcome remains a no-op.
- AssessRatingQualities owns journal precedence, unresolved groups and composition v1. ObtainJournalJudgment resolves complete revision-specific batches under journal v2. ObtainProfileJudgments resolves each complete group from the oldest compatible original batch under Profile v1 on the same lineage, revision, reaction and definition. Judges define question scope. The checks require complete coverage and compare whole recorded groups. Keep exact rendered questions, probabilities and native provenance once per judgment. Reference immutable source text. Commit useful work before proceeding.
- Require the exact resolved dependency identities. A fully journal-resolved assessment ignores Profile changes. Distinguish missing, empty and negative evidence. No independent Profile coverage state. AcceptRatingQualityScores rechecks eligibility, authority, applicable policies and evidence under locks. The assessment resolves the contributing source and determination. Rating passes those and the submitted value to RatingQualityScores v1. Read members through the current pointer, retain every set through the history association, and trace set ID separately from assessment ID. Distinguish reuse from new acceptance. Preserve all scoring rules, including Brilliant +2, journal reinforcement +5 and Profile reinforcement +3. Scoring-only changes reuse interpretation. Members contain only ordinary identity and timestamps, set, quality, signed score and explicit source.
- Preserve submission, Profile publication and explicitly scoped reconciliation through ordinary jobs. Reconciliation selects candidates without checking compatibility or forcing a rerun. Preserve request supersession and conditional acknowledgement. Never enqueue because of deployment or missing provenance.
- Observe every applied group, including identical and superseded results. Preserve all submitted revisions and exact score identities, values, timestamps, comparison clocks, ordering and authority. Audit both recorded formats for every source. Stop for ambiguous decisions. Remove classification, fallback trigger and obsolete processing after verification. No legacy URL mapping or recreated inference. [Activity and history](ratings_scoring_design.md#historical-ratings-and-quality-scores)

**Review criteria** Verify wire parity and invalid output rejection, selective reuse, changed dependencies, deterministic paths, downstream failures, concurrent re-entry, stale heads and owners, request recovery, privacy and deletion replay. Verify current and historical readers including recommendations, source counts, unlock and comparisons on an isolated populated restore before and after retirement. At both gates verify outstanding reassessment targets, Profile refresh generations and processing state, linked jobs, private payload digests, schedules and execution history. Require local and GitHub CI, diagram rendering, links and an independently reviewed release plan. Implementation review excluded live calls, production migration, merge and deployment.

## 7. Slice 4D — Glutton Profile synthesis lifecycle

**Status** [Production cutover complete](operations/profile_cutover.md#production-outcome) at `f60326a5`. The following scope and gates record the delivered change.

**Scope update.** The post-4C naming audit preserved the wire format, versions, probability keys, scores, timestamps and catalogue export. Both the single-rating and viewer jobs invoke the same scoring capability for initial and subsequent work. Keep viewer iteration in the job. [Side-by-side contracts](ai_artefact_cutover_design.md#workload-comparison-for-4d) · [Transition controls](operations/profile_cutover.md)

**Purpose:** Reuse a specialist result satisfying the complete inference contract independently of processing and publication while preserving Profile history and transactional user scoring.

**Maintainer decision.** Observe each existing revision as accepted business history. Preserve its ID, dates, narrative and annotated citation offsets. Store its nullable summary and ordered references to original journal submissions with historical film labels. The reference resolves the original text by owner and rating ID. Verify all business and pending state before retiring the old syntheses and their processing bodies. Retain no historical prompt, digest, version or incremental context. The first eligible processing invocation establishes an independent baseline. The migration schedules nothing. See the [dependency audit](ai_artefact_cutover_design.md#retirement-decisions-for-ratings-and-profile).

**Before 4D:** `RefreshTasteProfile`, `GenerateTasteProfile`, `TasteProfileSpecialist`, `NoteComparison`, `TasteProfileSynthesis`, `TasteProfileRevision` and `TasteProfile#publish_revision!`. Before this slice model inference and processing happen together, and synthesis, revision and reassessment commit together.

**Work:**

- Keep `RefreshTasteProfile` as the public capability. Separate external authorisation and request tracking from processing. Only initial absence of journals and publication returns immediately. Whenever evidence is sufficient let inference resolve compatibility regardless of journal text equality. Resolve journal evidence and pass it to `ObtainTasteProfileInference`, `BuildTasteProfileSynthesis` and `PublishTasteProfile` in sequence. Preserve native RubyLLM context binding, wire configuration and `store: false`.
- Persist the complete validated `TasteProfileInference` with production evidence and genuine provenance. Enforce response integrity, narrative and summary limits, empty-result consistency, unique ordered anchors, eligible and unambiguous quotes and distinct supporting films before insertion. Use `JournalEvidence` and `NoteComparison` for evidence selection and retained-note mapping. Resolve a full owner, evidence, policy and model match before considering an incremental basis. Rank same-policy inferences by continuous evidence coverage and retained text, including valid unpublished results. Without usable context, rebuild from all current eligible journals.
- `BuildTasteProfileSynthesis` maps equivalent journal IDs, formats claims and explanations, trims summaries, derives character offsets and projects deterministic clearing in memory. Preserve the narrative. Store the accepted fields, original journal references, processing version and direct same-owner inference link on new revisions. A generated no-pattern result has an inference. Clearing has a processing version alone. Observations have neither inference nor processing version. Resolve the minimum through current journal policy, keeping storage constraints structural and historical origins independent of later thresholds.
- A viewer-owned `TasteProfile` may own inferences before its first authoritative revision. Readers determine availability from publication. Protect the optional earlier inference basis and revision lineage with same-owner keys. Delete published and unpublished history through the owner. An initially empty, unchanged Profile creates no parent or artefacts.
- Through the existing model action, publish under the active-owner lock and recheck live evidence, applicable policies, citation provenance and current accepted coverage. An equivalent current result satisfies replay and leaves scoring untouched. A competing current result covering the same target prevents duplicate or regressive acceptance. Only an eligible candidate advancing the accepted evidence or policy can publish a replacement. Keep revision, scoring request and enqueue atomic.
- Preserve the scheduled dispatcher, GoodJob execution and the `TasteProfileRefreshRequest` generation lifecycle. A failed execution leaves the applicable refresh request outstanding. The next eligible execution can reuse committed work. Acknowledge only the captured generation after valid completion. Policy-only reconciliation uses existing GoodJob admission, even in the absence of a journal request.

**Review and acceptance criteria:**

- [x] Verify synthetic increases and decreases in the supporting-film minimum against the same schema. Verify the three publication origins, current reconciliation eligibility and `scored` and `already_scored` outcomes.
- [x] Verify renamed database objects, job classes, stored queue, labels, arguments and schedules, finished and retryable history, cross-workload readers, restored deletion replay, independent backup and stop gates.
- [x] Verify initial, pending-journal, manual and policy reconciliation entry points through the normal job and configured provider boundary. Preserve unchanged, incremental and clearing behaviour, summary, narrative and citation offsets and IDs.
- [x] After establishing a baseline, resubmit a journal with identical relevant content under a new rating ID. Invoke refresh with unchanged applicable policies. All callers use the same processing path. Assert zero provider requests, no new inference or revision, and no new Profile-driven rating quality scoring request or enqueue. Assert the original inference, evidence IDs and citation offsets stay intact. The ordinary scoring job for a new rating keeps its own contract.
- [x] A processing-only refresh reuses the compatible inference that produced the published revision, independent of the current revision ID. Changed relevant evidence or inference policy requires applicable fresh inference. Exercise changed citation processing and remapping, a context-only change on normal invocation and stale source context during work. Film context changes alone schedule nothing.
- [x] Through scheduled dispatch and `RefreshTasteProfileJob`, simulate an operational synthesis failure after committing valid inference for an owner with no revision. The parent and inference survive, readers report no published Profile and the captured request remains outstanding. On an eligible retry, reuse the inference, publish once and acknowledge only that generation. Verify a newer generation survives supersession and that a policy-only failure can recover through GoodJob without a journal request.
- [x] Fail a revision insert, request write or enqueue. Independently persisted artefacts and any previous authoritative revision survive. Verify retry, eligible advances, stale policies and evidence, equivalent and competing publication, and exactly one user scoring enqueue for an accepted replacement.
- [x] Distinguish clearing from a valid generated no-pattern result. Verify published and unpublished account deletion and restore replay, cross-account dependency constraints, clean reconstruction after observation and after policy changes with or without new notes, subsequent incremental refresh, citation provenance, and Home, Profile and Ratings readers.
- [x] Keep native request and response integrity, usage reporting, zero automatic retries and content-free activity and traces consistent with migration closeout.
- [x] Reject invalid anchors, conclusions and citations before inference persistence. Verify that a subsequent addition can extend a valid unpublished inference after failed processing or publication. Preserve original quotes and meaningful incremental inputs without reconstructing them from published offsets.

## 8. Slice 4E — Cross-workload verification and closeout

**Mandatory review for 4E and all subsequent AI work.** Map validity, compatibility and acceptance separately for each producer and consumer. Demonstrate invalid output cannot be reused, a valid result can cease to match without being rewritten, and downstream rejection preserves valid work. Exercise recovery with unchanged and changed dependencies. Explain the independent value of each persisted result.

### Reviewed implementation

The maintainer accepted [PR #235](https://github.com/adambelton/glutton/pull/235) at [`6cab2163`](https://github.com/adambelton/glutton/commit/6cab2163ae773a5c78f7049ce65d8bff8b26e100). The [squash merge](https://github.com/adambelton/glutton/commit/b6a2571781d0aec7213e6d4a09a11b42111fc42c) at `b6a25717` had the identical Git tree. [Decision matrix and audit dispositions](#11-decision-traceability-at-completion)

- **Local verification.** The focused suite passed 341 tests and 4,716 assertions. Full `RAILS_ENV=test bin/ci` passed all checks including 1,117 Rails tests and 93 browser tests with no failures, errors or skips. The separate SQLite snapshot test passed. [PR Repository checks](https://github.com/adambelton/glutton/actions/runs/53150311637) passed.
- **Cross-workload verification.** A transactional probe with synthetic transports passed 21 assertions. A Registry assignment fed scoring. Two Profile publications requested viewer scoring. The second reused the journal judgment and refreshed only the Profile judgment. Two accepted sets preserved history with one current contribution. Replaying unchanged work made no additional calls. Recommendation, activity, application and admin readers passed regression checks.
- **Accepted cutover evidence.** The schema and migration paths were unchanged. The maintainer credited the populated comparisons, retirement gates and recovery verification from the releases below. No additional populated rehearsal was needed. Historical observations retain business meaning without invented processing lineage.

| Production cutover | Verified preservation |
| --- | --- |
| [4B Registry](operations/registry_attribution_cutover.md#production-outcome) | 98,346 memberships across 4,826 observed sets. Eleven films remained without a set. |
| [4C Ratings](operations/ratings_scoring_cutover.md#production-outcome) | 1,990 submissions, 4,727 accepted sets and 115,664 scores. Source corrections preserved numerical contributions. |
| [4D Profile](operations/profile_cutover.md#production-outcome) | 35 revisions, 183 journal references, 115,664 scores and 98,346 memberships. Legacy Profile processing storage was retired. |

**Accepted limits.** The maintainer accepted the limits of the synthetic tests and operational evidence. The tests demonstrate possible failure paths without establishing a production incident. The prior metadata review found no Profile refresh jobs or executions in the retained seven-day window. Exposure outside that window remains unknown. Keep native transport debug logging disabled for private inputs because raw errors can appear before application handling. Continuity of [managed point-in-time recovery](operations/third_party_services.md#render-managed-backup-incident) remains a separate operational concern.

### Production verification

**Slice 4E and original Increments 4 and 5 closed on 1 January 2027.** [Main Repository checks](https://github.com/adambelton/glutton/actions/runs/53151906529) passed for `b6a25717`. Both production services deployed that revision automatically from `main`. The Render trigger remained `checksPass` on both services. This release introduced no schema, migration, policy or trigger changes. Verification used anonymous reads and ordinary scheduled work. No live inference, production reconciliation or data retirement was initiated.

| Check | Observed result, UTC |
| --- | --- |
| Render | Worker `dep-dcrrkf40916s73bvd760` live at 14:38:31 and web `dep-dcrrkf40916s73bvd6pg` live at 14:39:08. Normal database preparation ran. The outgoing worker began shutting down at 14:40:31. The new worker processed the 14:41 sweep. |
| HTTP and database | Both `/up` and the database-backed landing page returned HTTP 200 on `glutton.watch` and `glutton-production-web.onrender.com`. A TLS read-only connection confirmed migration version `20261231163000`. |
| Scheduling and backlog | At 14:45 the new worker completed the domain event sweep, worker health check and pending Profile dispatcher. At 14:45:22 no jobs or event deliveries were due and no Profile refresh or scoring requests were pending. All 15 GoodJob executions since web startup finished without error, including work during worker overlap. |
| Telemetry | From 14:37:48 to 14:45:29, a Honeycomb query filtered by the full deployed SHA in `service.version` showed four HTTP 200 server spans and eleven consumer spans on the new revision. Worker health was `healthy`. The scheduled health trace had no publish or process error. No spans carried `error.type` and no unexpected application errors appeared in Render logs. |

### Original review criteria

These criteria explain the verification scope and the release evidence above.

- Exercise all capability and reconciliation entry points with configured provider stubs and audit ownership across all three workloads: operation produces or retrieves its own compatible artefact; independently persisted valid content survives downstream failure; consumers do not manage cache lookup, provider details or upstream policy compatibility; accepted sets/heads are authoritative and historical versions are retained.
- Audit policy version authority and inference/interpretation separation, legacy provenance and currentness, answer coverage, exact input relationships, concurrency, locks, normal jobs and idempotent publication. Identify justified domain differences; no generic abstraction for superficially similar code.
- For each workload verify business history before and after retirement, the reason for each duplicate reference and each retained processing dependency, and the required diagrams. Resolve outstanding evidence and recovery decisions with the maintainer. No cross-domain cleanup sweep.
- Run cross-domain regressions: Registry current set feeds Ratings; Profile publication requests user-scoped scoring; unaffected inference is reused; recommendation, activity, UI and admin reads remain as intended. No implicit reattribution from new history or profile changes.
- Audit after cutovers for obsolete JSON duplication/writers/readers, provider-specific domain logic, direct OpenTelemetry, stale Foundation/Langfuse references, privacy/deletion/restore replay and migration compatibility. Remove obsolete paths only when evidence and rollback plan support it; note deferred cleanup.
- Run focused synthetic checks and full local and repository CI on the review candidate. Credit the verified populated [Registry](operations/registry_attribution_cutover.md#production-outcome), [Ratings](operations/ratings_scoring_cutover.md#production-outcome) and [Profile](operations/profile_cutover.md#production-outcome) migration and recovery evidence while schema and migration paths remain unchanged. Reassess rehearsal scope if either changes. Compare representative pre/post data counts and current visible state, old records and lineage. Document actual results and any gaps.
- Update implementation plan, architecture standardisation, maintainer reference, relevant domain lifecycle/conventions, reconciliation guidance and Film Analysis proposal. Record decisions, concrete models/input contracts, policy mapping, acceptance rules, examples and operational recovery. Keep original closeout and historical evidence intact. Mark 4/5 complete only when every slice's applicable checks and approved verification gates are satisfied.
- If hosted verification is warranted, propose minimal scenarios with explicit inference plan/expected cost, synthetic isolation, credential-safe preflight, expected state/telemetry, teardown and limitations. Separate approval required for paid inference, production merge/deployment, migration/operational actions and reconciliation. No new live call simply because this is a persistence refactor; existing live 3C verification is not invalidated by assumption.

**Gate:** A final decision-to-evidence matrix proves the five decisions across applicable workloads. No open functional or integrity regression, unexplained legacy migration/compatibility gap or undocumented failure path. Any residual limitations explicitly accepted by maintainer. Keep evaluation (6) and Film Analysis (7) next and independent.

## 9. Common slice PR review checklist

Every AI implementation PR must identify the validity contract, compatibility decision and acceptance checks at every handoff. Every implementation PR includes the following, even if a criterion is not applicable (state why).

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
| Merge gate | Normal PR for maintainer review with green checks and all slice criteria addressed. No automatic merge or deployment. Identify the next slice only. |

Use normal Rails tests and fixtures, native/provider stubs and existing harnesses, rather than creating a general evaluation or live-test platform. Include tests capable of failing if an implementation accidentally dispatches inference instead of reusing an artefact, persists malformed results, changes accepted history or leaks private evidence. No policy fixture changes that alter actual production configurations.

For each claimed criterion provide a test name, relevant source/migration location, or concrete verification result. "CI passed" alone is not evidence for an architectural requirement. On review, trace all changed paths, not only new classes. Resolve findings and re-review final head SHA before merge.

## 10. Future Film Analysis guardrails (not implementation scope)

Preserve the existing proposed 11 specialist responsibilities and separate review stages; validate the same submission contract for Codex-assisted and RubyLLM-backed work. Establish role, film/cut and evidence scope, exact dependency versions, policy, source/rights and executor provenance where applicable. Store validated observations, curated evidence, specialist submissions, composed analyses, plans, editorial findings/approvals and business publications at meaningful boundaries. Do not blindly persist every transformation.

An approved observation about a door locking may support story causality, loss of character agency and an encounter. Correction of its sound description should allow unaffected dependent work to stand where dependency identity proves compatibility; otherwise conservatively reconstruct. A render error should not erase approved knowledge or draft artefacts. A revised composition/presentation may use unchanged accepted knowledge. An approved older submission is not approval of a regenerated version. Use exact revision links, not current mutable pointers masquerading as historical inputs.

Film Analysis owns its dependency contracts, review and publication. Native RubyLLM owns technical inference. Shared mechanics are introduced only when demonstrated by the implementing workflow. No Foundation attempt ledger requirement or generic DAG engine. Private journals are outside this pipeline; preserve source licensing, authorised evidence and historical source qualifications.

Retain the original validation sequence: independently rebuild Zombieland, World War Z, Annihilation and a genuinely unfamiliar fourth film verified against experiment inventories. Only after all four pass may the 50-film validation pool proceed. Registry's potential JEV attribution experiment and later attribution policies (including defining scorable versus additional unscorable qualities) are distinct, not part of current quality attribution or this implementation plan. No pilot inference without separate approval.

## 11. Decision traceability at completion

The maintainer accepted the five decisions and supporting evidence for [PR #235](https://github.com/adambelton/glutton/pull/235). The [workload diagrams](ai_artefact_cutover_design.md#explicit-orchestration) show where each operation reads, commits and recovers.

| Decision | What the implementation guarantees | Evidence accepted |
| --- | --- | --- |
| D1 — Meaningful artefacts | Registry selection and Ratings composition produce independent decisions worth retaining. Profile inference survives separately. Its inexpensive projection of offsets and publication fields runs in memory. | [Selection recovery](../test/services/registry/quality_management/quality_assignment_recovery_test.rb), [scoring persistence](../test/services/ratings/quality_scoring/score_rating_qualities_persistence_test.rb) and [Profile projection failure](../test/jobs/ratings/refresh_taste_profile_job_test.rb) preserve earlier successes. |
| D2 — Producer ownership and compatible reuse | Validate the full result before persistence. On invocation match relevant inputs, scope, model and policy. Trust committed answers. A downstream change preserves compatible upstream work. Observed history carries no invented processing versions. | [Ratings scope and policy changes](../test/services/ratings/quality_scoring/score_rating_qualities_test.rb), [Registry compatibility](../test/services/registry/quality_management/quality_assignment_compatibility_test.rb) and [Profile reconstruction](../test/services/ratings/taste_profiling/refresh_taste_profile_test.rb) verify selective reuse and fresh calls. |
| D3 — Acceptance and supersession | Consumers enforce ownership, business eligibility and freshness under lock. Registry remains initial-only. Ratings replaces the current set and preserves history. Profile publication keeps original citations on equivalent resubmission. | [Competing assignments](../test/services/registry/quality_management/quality_assignment_concurrency_test.rb), [viewer scoring](../test/jobs/ratings/score_rating_qualities_for_user_job_test.rb), the three production comparisons and reader regressions cover current, historical and unaccepted work. |
| D4 — Transactions and recovery | Commit useful inference and interpretation before business acceptance. Publish set, members and head together, or revision, scoring target and enqueue together. Domain requests track outstanding obligations. GoodJob tracks executions. | Injected write, enqueue and interruption failures left earlier results reusable. [Deletion and restore replay](../test/services/identity/account_administration/account_deletion_log_test.rb) preserved the other viewer’s work. [Reconciliation tests](../test/tasks/ratings_reconciliation_test.rb) exercised explicit admission. |
| D5 — Film Analysis extension | Each specialist owns validity and compatibility. Consumer acceptance and editorial approval are distinct. Approval attaches to exact versions. New editorial requirements change inputs. Preserve independently valuable work after downstream failure. | [Proposal review](film_analysis_proposal.md#specialist-submissions-and-downstream-decisions) retained eleven responsibilities and separate gates. Readiness applies within an authorised scope and budget. This decision establishes design direction only. |

### Audit dispositions

| Finding | Accepted correction |
| --- | --- |
| C1 | Profile inference rejects null characters in nested response text and persisted response metadata before JSONB insertion. Storage incompatibility remains distinct from domain rejection. |
| C2 | Unexpected failures of native generation become content-free failures without the original cause. Specific mappings remain. Local result handling and persistence failures stay diagnosable. |
| C3 | The scoring request derives its viewer from the revision’s Profile. A stale acknowledgement cannot remove a replacement. Two-viewer tests cover closure and replay. |
| A1 | Each Ratings acquisition operation resolves Judge settings when invoked. Baseline scoring needs neither Judge. Complete journal decisions bypass Profile configuration. A required missing policy still fails on replay. |
| A2 | A missing film reports `removed` on the Registry operation and enclosing job. Readiness and unexpected technical failures still fail. |
| X1 | Removed unused Registry exception fields `provider_response` and `request_sent`. Native observations remain the source for inference activity. An exception cannot prove billing. |
| N1 | Aligned model labels, probabilities, history and activity scoring names, rating-film lineage, lock diagnostics, tests and benchmark source constants. Preserved product wording, historical jobs and external formats. |
| DOC1 | Recorded the completed Profile cutover separately from its local rehearsal and the managed recovery concern. |
| DOC2 | Corrected [operator recovery](assessment_reruns.md#operator-recovery), inference accounting, projection and retry guidance. Viewer jobs revisit current ratings. Zero matches retain a completed Registry assessment. Failed selection retains only the judgment. |

**Additional decisions.** Ratings matches the entire required question group without repeating probability validation. Consumers have no general duty to detect direct database corruption and must never repair data by inventing answers or calling a model. Each Profile inference deliberately retains the complete owner-scoped journal and context snapshot for historical inputs, citations and independent reconstruction. Only compatible prior inference, including unpublished work, can supply incremental context. A new inference policy starts from all eligible evidence without earlier conclusions. A processing-only change can reuse compatible inference. An equivalent resubmission with unchanged context and policies preserves the revision and original citations without creating another viewer scoring request.

## 12. Reference material

The following references support the approved decisions and their application in future work.

- [Cutover inventory](ai_artefact_cutover_design.md#current-implementation-inventory) — repository evidence carried forward from the exploratory inventory at `5e9e4fea`, with superseded recommendations identified.
- `docs/ai_architecture_standardisation.md` — original roadmap and forward-only policy contract; update active requirements.
- `docs/ai_maintainer_reference.md` — completed RubyLLM migration and operational verification.
- `docs/implementation_plan.md` — task sequencing.
- `docs/ai_model_services_design.md` — existing domain/service responsibilities.
- `docs/assessment_reruns.md` — applicability and reconciliation.
- `docs/film_quality_requirements.md` — Registry semantics.
- `docs/film_analysis_proposal.md` — hybrid role contracts, canonical knowledge and briefs, pilot and rollout.
- `docs/product_brief.md` — account/privacy requirements.
- `docs/task_template.md` and repository guidance — owning task records and normal release process.

This specification and the [approved cutover design](ai_artefact_cutover_design.md) record the baseline for the implementation and release evidence. Use the [standing conventions](ai_architecture_standardisation.md#validity-compatibility-and-acceptance) when reviewing new work.
