# AI architecture standardisation

Status **Increment 1A deployed. Increment 1B prepared for review and a separately authorised cutover.**  
Supporting owner **Foundation**. Registry and Ratings own changes to their application workflows and records.

The [maintainer reference](ai_maintainer_reference.md) describes the running application. The [AI model services design](ai_model_services_design.md) explains current domain patterns and their migration boundary. The [reference index](ai_and_film_analysis_references.md) identifies the evidence behind these decisions. This plan establishes the prerequisites for the [Film Analysis domain and workflow](film_analysis_proposal.md).

## Current starting point

Registry and Ratings use a shared direct TypeSafe client for Jev judgments. Ratings uses the configured OpenAI SDK for Glutton Profile synthesis. Langfuse receives explicitly instrumented AI traces. GoodJob and durable domain events provide existing background and coordination infrastructure. Shared AI execution persistence, RubyLLM integration and the Film Analysis domain are planned.

Registry records an initial quality assessment before applying its selected links, so a failure or unapplied proposal can remain inspectable. Ratings currently commits a score assessment with its applied set. Profile synthesis commits the proposal, published revision and reassessment request together. These differences explain which history is recoverable today and must survive naming changes.

## Agreed terminology

| Term | Meaning |
| --- | --- |
| Agent | A configured generative AI specialist. |
| Judge | A configured capability for typed judgements about supplied evidence. |
| AI execution | One logical model invocation. Each new model invocation within an agent turn or tool loop has its own execution. |
| Execution attempt | An individual physical attempt to fulfil the invocation, including retries. |
| Model response | Information returned by an AI model. A failed or uncertain attempt may have no complete response. |
| Assessment | A domain-specific examination of evidence resulting in proposed conclusions. |
| Assessment result | The conclusions produced by an assessment. |
| Synthesis | The combination of evidence into a coherent representation. |
| Acceptance | The owning domain's decision to adopt proposed information as authoritative. |
| Revision | An identifiable historical version of accepted information. |
| Evaluation or eval | Measurement of AI capability performance against defined criteria. |

A domain operation can use zero, one or multiple executions, including results from earlier executions. Use the operation's business responsibility to name it. A model response, a domain proposal and accepted state have separate identities and lifecycles. A GoodJob execution or a specialist task may cover multiple model invocations and can also complete without one.

## Naming standardisation and storage compatibility

| Previous application name | Increment 1A application name | Increment 1B physical storage |
| --- | --- | --- |
| `Registry::FilmQualityEval` | `Registry::FilmQualityAssessment` | `film_quality_assessments` and `film_qualities.film_quality_assessment_id` |
| `Ratings::RatingQualityEval` | `Ratings::RatingQualityAssessment` | `rating_quality_assessments` and `rating_qualities.rating_quality_assessment_id` |
| `Ratings::TasteProfileRevisionEval` | `Ratings::TasteProfileSynthesis` | `taste_profile_syntheses` and `taste_profile_revisions.taste_profile_synthesis_id` |
| `EvaluateInitialFilmQualities` | `AssessInitialFilmQualities` | Service only. Preserve the question policy and its version. |
| `EvaluateRatingQualities` | `AssessRatingQualities` | Service only. Preserve journal and profile policies and their versions. |

Retain `AssignInitialFilmQualities`, `ScoreRatingQualities`, `GenerateTasteProfile` and `RefreshTasteProfile`. Their verbs describe different roles. Use `Rating#apply_quality_assessment!(assessment:)`, `Film#apply_initial_qualities!(assessment:)` and `TasteProfile#publish_revision!(synthesis:)`. These actions retain their owning domain and existing acceptance rules. Relabel new application-facing uses of the legacy eval names, including associations, operator labels and test helpers, while preserving compatibility at the stored and deployment boundaries.

The deployed Increment 1A explicitly maps the three renamed Rails models and their associations to `film_quality_evals` / `film_quality_eval_id`, `rating_quality_evals` / `rating_quality_eval_id`, and `taste_profile_revision_evals` / `taste_profile_revision_eval_id`. Pre-1A and 1A web and worker releases share that PostgreSQL schema. Job classes, serialized IDs, queues, concurrency keys, schedule, event contracts and post-deploy interfaces remain stable. The assessment services and their in-process callers can change together. [Production schema changes](development.md#production-schema-changes)

- Preserve row identities, ownership, nullability, uniqueness, checks and composite provenance. Registry's association uses the same-film composite link. Ratings scores use the same-rating composite link. Profile revisions use a unique synthesis link and a same-profile composite foreign key. Preserve existing delete behavior and indexes. [Registry schema](../db/migrate/20261029130000_create_film_quality_catalogue.rb) · [Rating assessment schema](../db/migrate/20261107120000_create_rating_quality_evals.rb) · [Profile schema](../db/migrate/20261108110000_create_taste_profiles.rb) · [Empty profile constraints](../db/migrate/20261204100000_allow_insufficient_taste_profile_evidence.rb)
- The deployed 1A score-source trigger and SQL consumers still use the legacy physical identifiers. The 1B migration replaces the trigger function, and the target Ratings history SQL and catalogue extractor use the corresponding new identifiers. The extractor keeps its existing SQLite snapshot contract. [Score-source trigger](../db/migrate/20261204123000_add_score_source_to_rating_qualities.rb) · [History query](../app/services/ratings/quality_scoring/rating_quality_changes.rb) · [Catalogue extraction](../script/film_knowledge/extract.sql)
- Keep historical JSON, telemetry and event contracts readable. Inherited evidence keys refer to original row IDs. Historic trace attribute names and snapshot format can keep their existing spelling. Keep the versioned Registry question policy asset name for the existing experiment reader, and keep the emitted `:unrecorded_evaluation` failure reason for operational diagnostics. A change to these interfaces needs a separately justified compatibility contract. The rename itself preserves acceptance, ranking, scoring and failure behavior.

## Foundation AI and RubyLLM

Foundation owns the shared execution infrastructure under `Foundation::Ai`, using the application's existing `Ai` inflection. Foundation owns provider integration, configuration mechanics, approved transport and retry behavior, execution accounting, and telemetry. Each product domain owns its evidence preparation, versioned prompts and question policies, model and workload policy, semantic validation, interpretation, acceptance, accepted state and revisions.

Adopt RubyLLM as the shared inference integration. Use `RubyLLM::Agent` for configured generative specialists and `RubyLLM::Judge` or `RubyLLM.judge` for typed judgements. RubyLLM supports OpenAI inference and TypeSafe's System One protocol. Jev remains the judgment model for the existing TypeSafe workloads. A RubyLLM judgment supplies typed model answers to domain code. Provider support establishes a migration path; compatibility with Glutton's exact requests and responses must be verified before switching either workload. [Agents](https://rubyllm.com/agents/) · [Judgments](https://rubyllm.com/judgments/) · [TypeSafe provider](https://rubyllm.com/configuration-providers/#typesafe) · [Structured output](https://rubyllm.com/structured-output/)

- Verify TypeSafe parity for the pinned model and model echo, state and question IDs, criteria, typed probabilities and exact answer set, response validation, byte/call/spend limits, timeouts, retry behavior, failure translation, usage and trace payload boundaries. Test at the configured client boundary with existing representative requests and responses.
- Verify OpenAI Responses parity for the pinned model, inputs, effective prompt/schema settings, strict structured output, effort and token limits, disabled truncation, provider storage settings, refusal and incomplete output, timeout, retry behavior, usage and domain validation. Include the existing connection diagnostic when reviewing remaining SDK consumers.
- Preserve existing prompts, question versions and domain rules throughout provider consolidation. Keep Langfuse explicit and scoped. Compare correlation, usage, outcome and payload privacy with current traces. Count usage once per observed attempt, with unknowns represented explicitly. Retire redundant generative or typed execution paths once their retained callers have migrated. Keep `ProviderRequest` for non-AI integrations that still need its bounded HTTP behavior.

## Technical execution persistence

Introduce `Foundation::Ai::Execution` and `Foundation::Ai::ExecutionAttempt`. An execution identifies one logical invocation and its correlation to the caller. Attempts identify observable physical requests used to fulfil it. A transport failure with uncertain delivery remains distinguishable from a locally rejected request, an accepted provider response, and a domain rejection. A fallback must retain the effective provider and model of each attempt. Associate several invocations with a domain operation or workflow task using its correlation, without treating the parent as a single model call.

Record provider and model, effective non-secret configuration, request and response provenance, execution and attempt identities, outcome, timing, retry history, token consumption, available cost and trace correlation. Distinguish reported, estimated and unknown measurements and avoid attributing one cost to both the execution and its attempts. Use instrumentation to help reconcile observable attempts; a trace or notification alone does not establish durable delivery, complete billing or domain acceptance. [RubyLLM instrumentation](https://rubyllm.com/instrumentation-events/)

Agree content capture, access, deletion and retention before storing request and response material. Reference protected artifacts where useful. Avoid storing private data again simply because it crosses the execution boundary. Keep domain evidence and accepted conclusions with the owning domain. Preserve the existing Ratings trace privacy boundary and protect credentials from records, traces and logs. Execution schema and the correlation mechanism remain implementation decisions.

## Domain assessments, acceptance and accepted history

Persist proposed domain information separately from authoritative state. A proposal can refer to earlier executions or complete deterministically. Preserve enough lineage to identify failed, rejected and superseded work at the appropriate technical or domain boundary. Execution outcome and acceptance decision carry separate meanings. For example, provider success can lead to a valid proposal that has become stale by the time the owner attempts to apply it.

Acceptance is an atomic owning-domain action. Verify current inputs and expected head under the owning lock, reject stale work and link each accepted state to its originating assessment or synthesis. Make duplicate submissions, retry after partial execution, supersession and policy changes explicit. Shared conventions do not require identical table structures or uniform editorial decision rules. Preserve the latest valid accepted state when work fails. Existing values, evidence records, historical identities and current read behavior survive migration. Historical execution or decision details that were never recorded remain unknown.

| Domain | Accepted-state direction |
| --- | --- |
| Registry quality attribution | Introduce coherent versioned quality sets with a current accepted revision and traceable attribution or editorial provenance. Preserve the existing associations and current membership when establishing a migration baseline. Where older assessments exist, retain their links. The date an existing set is observed during migration does not establish its original acceptance date. Preserve the initial-assignment policy, existing per-category ceilings and consumer behavior. Automatic re-attribution remains outside this work. |
| Ratings quality scoring | Preserve current rating revision and whole applied score-set semantics, older sets and source provenance. Make accepted set history and its origin explicit. Keep the same journal, profile and overall-rating rules, coverage and supersession behavior. |
| Glutton Profile | Preserve immutable revisions, preview linkage, citation offsets and latest published revision behavior, including deterministic empty outcomes and the transactional reassessment request. Keep private evidence ownership and deletion behavior. |

## Conventional AI evaluations

Reserve evaluation terminology for performance measurement. Use RubyLLM evaluation capabilities where appropriate to run representative reference cases, apply semantic criteria and deterministic assertions, and detect regressions across model or policy changes. A deterministic application test checks program behavior. Structured output validation checks a result's shape and contract. An evaluation measures quality across cases. Acceptance decides which particular domain result becomes authoritative. Independent editorial review examines specific evidence and analytical or publication artifacts. Each has its own result and can use an appropriate Judge or deterministic check. [RubyLLM evaluations](https://rubyllm.com/evaluations/)

Keep approved, reproducible evaluation inputs and criteria, expected outcomes where available, configuration versions and limits, and comparable results. Keep private or licensed datasets in approved storage. Review evaluator agreement and uncertainty before making an evaluation a release gate. Live tests and provider spend require separate authorization.

## Implementation sequence and verification gates

Increment 1A established the application terminology on the legacy schema. Increment 1B prepares the physical names and awaits an approved production cutover. Use the assessment and storage crosswalk above to scope the owning work. Increments sequence the work. Registry and Ratings still own changes to their respective records and acceptance rules.

| Increment | Independently verifiable completion |
| --- | --- |
| 1A. Application terminology | Establish the renamed models, services, application interfaces and Admin presentation. Verify autoloading, deployment overlap, existing queued jobs, history, fallback trigger, snapshot compatibility and unchanged prompts and policies on the legacy schema. |
| 1B. Coordinated physical storage rename | Replace the transitional mappings and verify dependencies, direct SQL, the trigger, recovery and reversible DDL in a single coordinated maintenance window. |
| 2. Foundation AI and technical execution persistence | Verify one logical execution can retain multiple attempts and distinguish preflight rejection, uncertain delivery and successful response. Check safe configuration capture, correlation, retention boundaries and accounting with provider doubles. Existing domain workflows still run through their supported entry points. |
| 3. TypeSafe/JEV and OpenAI consolidation through RubyLLM | Prove each existing workload's request, response, limits, failure, privacy and usage parity before routing it through RubyLLM. Exercise the normal entry points and retire overlapping execution adapters after the retained callers move. |
| 4. Domain assessment, synthesis and acceptance standardisation | Verify independent proposal persistence, zero/multiple/reused execution links, identifiable outcomes and atomic, freshness-checked acceptance. Exercise invalid responses, rejection, duplicate/superseded work and failure recovery without changing what viewers see. |
| 5. Accepted-state versioning and provenance | Verify Registry quality-set currentness and history, and preserve Ratings score sets and profile revisions. Confirm current read results, historical origin references, rollback and unknown legacy fields. No reassignment is triggered by migration. |
| 6. Conventional AI evaluation infrastructure | Run deterministic assertions and an approved, representative evaluation suite through its normal entry points. Verify data permissions, criteria, reproducibility, reported limitations and separation from domain acceptance. |
| 7. Film Analysis implementation | Establish durable domain contracts and the hybrid workflow before starting the four-film pilot. Apply pilot and rollout gates in the [Film Analysis proposal](film_analysis_proposal.md#validation-and-rollout). |

Before each increment, create the appropriate [working record](task_template.md), name the owning domain or supporting area, record the nearest existing entry point and intentional differences, and set acceptance criteria and rollback boundaries. As each increment completes, update the [AI maintainer reference](ai_maintainer_reference.md) to reflect implemented behavior and the [implementation plan](implementation_plan.md#ai-standardisation-and-film-analysis) to show the next step.

## Increment 1B production cutover

The [operator runbook and rollback sequence](operations/ai_storage_cutover.md) govern the prepared release. The migration uses one PostgreSQL transaction, in-place table and column renames, and a transactional trigger-function replacement. The target code uses conventional Rails mappings. The catalogue extractor switches physical identifiers with the release and retains its SQLite format.

The feasibility assessment recommends a separate maintenance window after 1A has run successfully on both services. Both web and worker can currently invoke `db:prepare` on independent deploys. Render's public maintenance gate leaves private consumers and the worker active unless they are separately held.

- Run one versioned PostgreSQL transaction to rename the three tables and their foreign-key columns and replace the rating-quality score-source trigger function. Bound lock waits. Preserve IDs, indexes, checks, nullability, uniqueness, cascades and same-parent provenance. Implement and rehearse a transactional down path, including the original trigger. Test a populated up/down round trip with compatible writes between them.
- Update literal Ratings history SQL and the catalogue extraction inputs. Keep published snapshot and persisted provenance contracts unless separately agreed. Remove transitional model and foreign-key mappings once the new application and schema start together.
- Before approving the window, verify public traffic gating, private and operator access holds, worker drainage and shutdown, scheduler quiescence, autodeploy and post-deploy hook isolation, exact target and fallback builds, one authorised migration executor, a direct connection and role, and production recovery access and a usable recovery point. Rehearse release and rollback including a partially started replacement, and approve the maintenance window and rollback cutoff.
- Keep the GoodJob queue. Verify the web privately against PostgreSQL, then start and verify the matching worker before reopening. If reverting, stop both consumers and reverse the DDL before starting the 1A builds. A compatible reverse migration preserves post-cutover writes. Use point-in-time restoration only when reversal or forward recovery is unsafe and reconcile effects and writes since the recovery point.

## Decisions to resolve in the owning tasks

- Increment 1B needs a rehearsed operational sequence, approved outage and rollback cutoff, and verified recovery access.
- Foundation execution persistence needs a correlation and retention contract, including privacy, attempt identity, fallbacks and uncertain provider outcomes.
- Domain acceptance and versioning need their own storage choices and migration baselines. Keep old histories interpretable and verify current reads against the existing contracts.
- Evaluation work needs approved representative cases, budgets and criteria. Film Analysis model design and rollout remain in its [separate proposal](film_analysis_proposal.md).
