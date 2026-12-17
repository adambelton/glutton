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

The deployed Increment 1A explicitly maps the three renamed Rails models and their associations to `film_quality_evals` / `film_quality_eval_id`, `rating_quality_evals` / `rating_quality_eval_id`, and `taste_profile_revision_evals` / `taste_profile_revision_eval_id`. Pre-1A and 1A web and worker releases share that PostgreSQL schema. Job classes, serialized IDs, queues, concurrency keys, schedule and event contracts remained stable during the naming changes. The assessment services and their in-process callers can change together. [Production schema changes](development.md#production-schema-changes)

- Preserve row identities, ownership, nullability, uniqueness, checks and composite provenance. Registry's association uses the same-film composite link. Ratings scores use the same-rating composite link. Profile revisions use a unique synthesis link and a same-profile composite foreign key. Preserve existing delete behavior and indexes. [Registry schema](../db/migrate/20261029130000_create_film_quality_catalogue.rb) · [Rating assessment schema](../db/migrate/20261107120000_create_rating_quality_evals.rb) · [Profile schema](../db/migrate/20261108110000_create_taste_profiles.rb) · [Empty profile constraints](../db/migrate/20261204100000_allow_insufficient_taste_profile_evidence.rb)
- The deployed 1A score-source trigger and SQL consumers still use the legacy physical identifiers. The 1B migration replaces the trigger function, and the target Ratings history SQL and catalogue extractor use the corresponding new identifiers. The extractor keeps its existing SQLite snapshot contract. [Score-source trigger](../db/migrate/20261204123000_add_score_source_to_rating_qualities.rb) · [History query](../app/services/ratings/quality_scoring/rating_quality_changes.rb) · [Catalogue extraction](../script/film_knowledge/extract.sql)
- Keep historical JSON, telemetry and event contracts readable. Inherited evidence keys refer to original row IDs. Historic trace attribute names and snapshot format can keep their existing spelling. The Registry question policy filename and experiment reader move together, preserving the exact versioned content. Keep the emitted `:unrecorded_evaluation` failure reason for operational diagnostics. A change to these interfaces needs a separately justified compatibility contract. The rename itself preserves acceptance, ranking, scoring and failure behavior.

## Foundation AI and RubyLLM

Foundation owns shared execution infrastructure under `Foundation::AI`. Use uppercase `AI` for the acronym in new Ruby constants and lowercase `ai` in paths and SQL. Rails applies the namespace inflection at the Foundation path. Product domains own specialist classes, model selection, prompts, questions, schemas, workload limits, evidence, interpretation, proposals and acceptance.

RubyLLM 2.2.3 is pinned and provides the native `RubyLLM::Agent` and `RubyLLM::Judge` classes. Foundation configures credentials, transport defaults, execution accounting and metadata-only tracing. Increment 3 is the migration gate for production workloads. Keep `ProviderRequest` available to TMDB, Wikidata, Wikipedia and any existing client that still needs it. [Implementation and operations](ai_maintainer_reference.md#foundation-ai)

### AI integration conventions

Prefer native RubyLLM capabilities for provider communication, typed results, accounting and instrumentation. Keep application policies independent of provider implementations. Isolate missing library capabilities in narrow compatibility utilities that can be removed independently. Document the condition for removing each utility and review it on dependency upgrades. Use behavioural regression tests at the normal application and provider boundaries to verify that upgrades preserve the guarantees Glutton relies on. [TypeSafe compatibility and upgrade checks](rubyllm_typesafe_compatibility.md)

## Technical execution persistence

`Foundation::AI::Execution` is one logical model invocation, `ExecutionAttempt` is one observed provider attempt, and `ExecutionContent` is optional private payload storage. The caller supplies a `business_operation_id` UUID that can span jobs and several specialists. `specialist_operation` names the work of one specialist. The transient `ExecutionContext` scopes that specialist’s technical execution without storing coordination state. A fallback stays under the same execution. Each later model round after tool activity creates another execution. Retry after domain validation requires a new execution. Business proposal and acceptance lifecycles remain with the domain.

The admission and finalisation writes require an autocommit boundary. Foundation persists the execution and reserves each attempt before dispatch. The user foreign key cascades through attempts and content, including after restore and account deletion replay. Capture is disabled by default. The current content interface requires an explicit workload decision and a user owner. The schema allows system-owned content. Its authorisation and retention will be designed alongside Film Analysis.

## Durable workflow orchestration alongside Film Analysis

| Level | Responsibility |
| --- | --- |
| Workflow run | Coordination state of the overall business workflow |
| Workflow step run | Lifecycle state of one specialist or deterministic unit of work |
| AI execution | One logical model invocation |
| AI execution attempt | One observed physical provider attempt |

A step may require zero, one or several AI executions. A successful execution only establishes a technical outcome. Step completion depends on business validation and the workflow's readiness and output contracts.

Film Analysis is the first identified use case that justifies durable workflow orchestration. Develop it alongside Film Analysis from demonstrated requirements. Consider a separate `Foundation::Workflows` namespace and provisional `WorkflowRun` and `WorkflowStepRun` models. Shared mechanics should cover durable lifecycle, business correlation, dependencies and readiness, input and output provenance, validation outcomes, progress, interruption, recovery, selective re-execution and GoodJob dispatch. The infrastructure must support deterministic steps independently of AI. Film Analysis owns the workflow definition, specialist responsibilities, business rules and accepted outcomes.

Foundation AI remains independently usable. Existing film quality assessment, rating quality assessment and profile synthesis can adopt Foundation AI while retaining their domain persistence and lifecycle. A future step can associate its invocations with the workflow's business correlation and add a step-specific provenance link once that contract exists. Increment 2 adds neither workflow persistence nor orchestration.

## Increment 3 behavioural parity

Migrate one owning workflow at a time. Verify the actual provider request, failure translation, usage, existing persisted evidence and observable business outcomes against its current client. Use provider doubles at the configured client boundary before considering a live check.

| Workload | Native or configurable | Application verification and remaining integration |
| --- | --- | --- |
| TypeSafe judgments | Native System One protocol and typed probability answers. Pin `jev-1.14.0`, select `typesafe` explicitly and preserve structured state, question IDs, instructions and criteria. Keep zero automatic retries. | Validate the exact model echo, entire answer key set, answer types, finite probabilities and usage before typed conversion. The 2.2.3 parser iterates requested questions and can discard unexpected answers. Validate duplicate keys on the original JSON bytes before generic JSON parsing. A narrowly scoped raw response boundary must therefore run before both parsers. Verify request and response byte ceilings, per-workload call and spend limits, existing read and elapsed-time limits, failure translation and Ratings trace privacy. Preserve Registry's separate evidence policy. |
| OpenAI Glutton Profile | Select the Responses endpoint and pin `gpt-6.1-terra`. The offline render probe used the current v2 instructions and strict named schema, low reasoning, 3,200 output tokens, `truncation: disabled` and `store: false`. | The probe rendered the same instructions and schema, but wrapped the JSON input in a user message and added `stream: false` and `include: ["reasoning.encrypted_content"]`. Verify the complete rendered request at migration, including parity or deliberate handling of those differences. Retain request size checks, timeout and retry policies, refusal and incomplete handling, usage validation, citation checks, exact evidence and provenance, and privacy restrictions. Compare existing connection diagnostics before considering retirement of the OpenAI SDK. |

Use the existing implementations as behavioural reference points and remove a custom safeguard only when the native replacement satisfies the same contract. [TypeSafe protocol](https://docs.typesafe.ai/go/api.md) · [Native judgments](https://rubyllm.com/judgments/) · [RubyLLM instrumentation events](https://rubyllm.com/instrumentation-events/)

Registry opts into raw System One compatibility on an isolated native RubyLLM context. Glutton owns workload budgets, independent execution persistence, correlation and domain acceptance. RubyLLM owns model selection, provider rendering, typed conversion, instrumentation and native accounting. Keep the remaining wire extensions removable, and reassess them alongside dependency upgrades. [Compatibility boundaries and upgrade criteria](rubyllm_typesafe_compatibility.md)

## Forward-only AI policy versions

Assign a new version to every effective policy change. Released versions are immutable, and versions advance monotonically within each independently versioned policy. Versions are the authoritative identifiers for selection, reconciliation and compatibility under the Increment 4 contract. Keep the full effective policy snapshots for provenance, audit and historical verification. Use version identifiers for compatibility without adding a parallel fingerprint system. During Increments 3B and 3C, continue using the existing content comparisons and evidence reuse rules.

| Version | Effective behaviour |
| --- | --- |
| V1 | Initial policy |
| V2 | Revised policy |
| V3 | Further revision |
| V4 | Republished V2 behaviour |

Restoring V2 behaviour after V3 is a new V4 release, even when its instructions and schema reproduce V2. Reconciliation to V4 may initially need new assessments or syntheses. Consider reusing compatible V2 results later if that preserves evidence compatibility, execution provenance and dependent results. Automatic historical restoration and policy-aware historical current-state selection are superseded options for Ratings.

Version Registry film quality attribution, Ratings journal evidence, Ratings profile evidence, Glutton Profile synthesis and each future Film Analysis specialist policy independently. Each owner decides which accepted results and dependencies a policy change affects. Publishing a replacement Glutton Profile continues to initiate the appropriate rating quality reassessment.

Keep emergency infrastructure and application rollback available. Preserve policy progression where recovery allows it. If recovering a release with policy changes, account explicitly for which policies the running processes can use, which work was admitted and which outcomes can safely be accepted. Investigate policy immutability, progression and publication safeguards in the corresponding increments.

## Domain-owned AI reconciliation

Deploying a policy makes it available to current workflows. Historical reassessment requires explicit authorisation. An accepted result stays available until a valid replacement is accepted. The owning domain determines which previously accepted results need reconciliation.

When an operator authorises asynchronous reconciliation of saved user results after a prompt or policy change, queue eligible work for the next available worker. A periodic sweep can recover pending work or handle routine background changes. It should not determine when the authorised operation starts. Preserve retry protection, evidence provenance and the owning domain’s acceptance rules.

| Responsibility | Owning domain decision |
| --- | --- |
| Provenance | Identify the instructions, policy, configuration, model and evidence used by the existing result. Retain links to reused evidence. |
| Compatibility | Determine whether the result still serves the current business policy. Compare effective inputs and rules. |
| Reconciliation | Select records or parts of a result for reassessment, regeneration or review. Admit work explicitly and support recovery. |
| Acceptance | Decide when a replacement can supersede an accepted result. Preserve the current result until its replacement qualifies. |

Foundation owns reusable execution accounting and technical provenance. Introduce shared reconciliation infrastructure only after multiple domain implementations demonstrate the same need.

- **Registry** owns film-quality compatibility and any future editorial reassessment of accepted qualities. Initial attribution remains an initial-only operation.
- **Ratings** owns the applicability of the journal and profile evidence policies, evidence reuse, reconciliation and score-set acceptance. Glutton Profile has its own synthesis compatibility, refresh eligibility and publication rules within Ratings. [Operator commands and recovery](assessment_reruns.md#assessment-policy-changes)
- **Film Analysis** will own when source, instruction or policy changes reopen analytical work, how changes propagate, and which accepted knowledge or brief revisions can be superseded. [Film Analysis proposal](film_analysis_proposal.md#deterministic-hybrid-workflow)

## Domain assessments, acceptance and accepted history

Persist proposed domain information separately from authoritative state. A proposal can refer to earlier executions or complete deterministically. Preserve enough lineage to identify failed, rejected and superseded work at the appropriate technical or domain boundary. Execution outcome and acceptance decision carry separate meanings. For example, provider success can lead to a valid proposal that has become stale by the time the owner attempts to apply it.

Acceptance is an atomic owning-domain action. Verify current inputs and expected head under the owning lock, reject stale work and link each accepted state to its originating assessment or synthesis. Future publication safeguards must prevent superseded policies and incompatible concurrent work from overwriting newer accepted results. Keep chronological acceptance wherever it satisfies domain requirements. Make duplicate submissions, retry after partial execution, supersession and policy changes explicit. Shared conventions do not require identical table structures or uniform editorial decision rules. Preserve the latest valid accepted state when work fails. Existing values, evidence records, historical identities and current read behavior survive migration. Historical execution or decision details that were never recorded remain unknown.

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
| 2. Foundation AI, RubyLLM adoption and technical execution persistence | Verify native specialists with provider doubles, durable invocation and attempt boundaries, private content handling and shared OpenTelemetry. Preserve the existing production entry points and traces. |
| 3A. Registry film quality assessment | Migrate first to a native judge and prove wire, failure, limits, evidence, acceptance and accounting parity. Deterministic and controlled local TypeSafe checks passed. Production rollout and smoke verification are pending. |
| 3B. Ratings quality assessment | Migrate the journal and profile evidence judgments. Preserve existing policy comparison, evidence reuse, provenance, chronological acceptance and reconciliation. Verify the shared per-assessment budget, private evidence, atomic score application and each active question and response contract. |
| 3C. Profile synthesis | Migrate the strict OpenAI Responses request. Preserve existing policy comparison, evidence reuse, provenance, chronological acceptance and reconciliation, including dependent rating reassessment on publication. Verify rendering, usage, refusals, incomplete replies, privacy and citations. Retire legacy integrations when their last retained consumers have moved. |
| 4. Domain assessment, synthesis and acceptance standardisation | Define the schema for dedicated policy version identifiers on applicable assessments and syntheses. Backfill from verified provenance and handle unknown historical versions explicitly. Introduce consistent version-based reconciliation queries and remove content comparisons that the version contract supersedes. Prefer conventional development and CI checks for released-policy immutability and forward progression. Verify independent proposals, reused execution links, identifiable outcomes and atomic, freshness-checked acceptance, including duplicate or superseded work and recovery. |
| 5. Accepted-state versioning and provenance | Reassess accepted-state needs against actual domain requirements. Preserve chronological Ratings score sets and profile revisions. Consider historical reuse only when its value justifies the compatibility and provenance work. Automatic historical restoration, policy-aware historical selection and acceptance pointers are uncommitted for Ratings. Registry and Film Analysis may need explicit editorial acceptance. Verify current reads, historical origins and unknown legacy fields without triggering reassignment. |
| 6. Conventional AI evaluation infrastructure | Run deterministic assertions and an approved, representative evaluation suite through its normal entry points. Verify data permissions, criteria, reproducibility, reported limitations and separation from domain acceptance. |
| 7. Film Analysis and durable workflow orchestration | Establish durable domain contracts and build the shared run and step mechanics against the Film Analysis workflow before starting the four-film pilot. Apply pilot and rollout gates in the [Film Analysis proposal](film_analysis_proposal.md#validation-and-rollout). |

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
- Agree production content retention before enabling any workload capture. Verify hosted trace ingestion and queries before retiring legacy Langfuse exports.
- Domain acceptance and versioning need their own storage choices and migration baselines. Keep old histories interpretable and verify current reads against the existing contracts.
- Evaluation work needs approved representative cases, budgets and criteria. Film Analysis model design and rollout remain in its [separate proposal](film_analysis_proposal.md).
