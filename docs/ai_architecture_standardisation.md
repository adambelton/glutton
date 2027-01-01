# AI architecture standardisation

Status **Increments 1A, 1B, 2, 3A, 3B and 3C complete. The RubyLLM migration and legacy diagnostic retirement are complete in production.** [Production closeout](ai_maintainer_reference.md#production-retirement-and-migration-closeout)

**Increments 4 and 5 are complete.** The maintainer accepted [cross-workload verification](ai_artefact_implementation_plan.md#8-slice-4e--cross-workload-verification-and-closeout). Increment 6 is next. Increment 7 remains a separate planned workflow.

Supporting owner **Foundation**. Registry and Ratings own changes to their application workflows and records.

The [maintainer reference](ai_maintainer_reference.md) describes the running application. The [AI model services design](ai_model_services_design.md) explains current domain patterns and their migration boundary. The [reference index](ai_and_film_analysis_references.md) identifies the evidence behind these decisions. This plan establishes the prerequisites for the [Film Analysis domain and workflow](film_analysis_proposal.md).

## Current starting point

The [maintainer reference](ai_maintainer_reference.md) owns the implemented paths and verification for Registry 3A and Ratings 3B. The [model services design](ai_model_services_design.md) owns the durable roles and failure boundaries. Retire this plan when its increments are complete, moving surviving architectural decisions into the relevant maintained documents.

## Agreed terminology

| Term | Meaning |
| --- | --- |
| Agent | A configured generative AI specialist. |
| Judge | A configured capability for typed judgements about supplied evidence. |
| AI execution | One logical model invocation. Each new model invocation within an agent turn or tool loop has its own execution. |
| Execution attempt | An individual physical attempt to fulfil the invocation, including retries. |
| Model response | Information returned by an AI model. A failed or uncertain attempt may have no complete response. |
| Inference | A native model interaction whose owning operation validates the result. Judges produce judgments. The Profile specialist produces the narrative, preview and supported conclusions. |
| Assessment | Domain interpretation of evidence, including Registry selection and Ratings composition. |
| Assessment result | The conclusions produced by an assessment. |
| Synthesis | The combination of evidence into a coherent representation. |
| Validity | A result fulfils the producing operation’s contract under the policy used to produce it. |
| Compatibility | Its inputs, dependencies and policy meet the requirements of the requested work. |
| Acceptance | A consumer successfully uses the result to produce or publish its own outcome. Business acceptance establishes authority. |
| Revision | An identifiable historical version of accepted information. |
| Evaluation or eval | Measurement of AI capability performance against defined criteria. |

A domain operation can use zero, one or multiple executions, including results from earlier executions. Use the operation's business responsibility to name it. A model response, a domain proposal and accepted state have separate identities and lifecycles. A GoodJob execution or a specialist task may cover multiple model invocations and can also complete without one.

## Validity, compatibility and acceptance

These conventions govern every current and future AI workflow. They describe decisions made by domain operations. They require no shared framework, status flags or execution ledger.

**Validity belongs to the producer.** Each independently persisted artefact must have a meaningful, independently enforceable contract. Enforce the whole policy, including semantic requirements, before committing success. A well-formed provider response can still fail that contract. Keep failed attempts in operational diagnostics and exclude rejected results from successful artefacts. Consumers trust persisted results without repeating or silently repairing the producer’s checks. Storage constraints protect shape, ownership and relationships. Compatibility checks include complete question scope. Detecting arbitrary direct database corruption is outside the consumer contract. Never substitute new inference or invented values for damaged data.

**Compatibility belongs to the producer for the requested work.** On invocation, resolve the relevant evidence, dependencies, coverage and policy. Return a compatible result where available. Otherwise produce a replacement through normal processing. A valid historical result can become incompatible and remain intact. A downstream policy change alone leaves upstream compatibility unchanged. Recovery and reconstruction use exactly the same rules. A changed dependency, policy release or new row never schedules work by itself.

**Acceptance belongs to the consumer.** The consumer checks its own policy, required dependencies, ownership and freshness. Successful use establishes acceptance at that step only. The same operation may accept inputs and produce an artefact with its own validity contract. Rejection, a stale write or operational failure leaves independently useful inputs available for compatible reuse. Business acceptance establishes authoritative state atomically and preserves superseded history.

| Workload | Validity | Compatibility | Acceptance |
| --- | --- | --- | --- |
| Registry | Complete quality probabilities satisfy the judge’s contract. | Film evidence, quality definitions and inference policy match. | Assessment selects qualities. Business acceptance makes the set authoritative. |
| Ratings | Complete evidence judgments satisfy the applicable question and probability contract. | Relevant evidence, questions, definitions and inference policy match. | Assessment composes the evidence. Scoring acceptance establishes authoritative scores. |
| Glutton Profile | The specialist meets narrative, summary, conclusion and citation requirements. | Relevant journal evidence and inference policy match for this owner. | Synthesis prepares annotations. Publication accepts a revision and requests scoring. |
| Film Analysis (planned) | A specialist submission fulfils its scoped contract. | Source material, dependencies and specialist policy match. | Synthesis uses the submission, editorial review decides approval and publication adopts the qualifying version. |

An independently useful artefact can refer to immutable dependencies and delegate reads. Store its own contribution and sufficient lineage. Add persistence only for work worth retaining independently. Orchestration coordinates producers and consumers while each keeps its decisions.

**Review criterion for every AI change.** For each boundary, name the producer and contract, the inputs and policy determining reuse, and the consumer’s acceptance and freshness checks. Demonstrate rejected output leaves no successful artefact, changed inputs cause selective reconstruction and failed downstream acceptance preserves compatible work and the current business result. Justify each persistence boundary and identify how retries recover.

## Naming standardisation and storage compatibility

| Previous application name | Increment 1A application name | Increment 1B physical storage |
| --- | --- | --- |
| `Registry::FilmQualityEval` | `Registry::FilmQualityAssessment` | `film_quality_assessments` and `film_qualities.film_quality_assessment_id` |
| `Ratings::RatingQualityEval` | `Ratings::RatingQualityAssessment` | `rating_quality_assessments` and `rating_qualities.rating_quality_assessment_id` |
| `Ratings::TasteProfileRevisionEval` | `Ratings::TasteProfileSynthesis` | `taste_profile_syntheses` and `taste_profile_revisions.taste_profile_synthesis_id` |
| `EvaluateInitialFilmQualities` | `AssessInitialFilmQualities` | Service only. Preserve the question policy and its version. |
| `EvaluateRatingQualities` | `AssessRatingQualities` | Service only. Preserve journal and profile policies and their versions. |

Retain `AssignInitialFilmQualities`, `ScoreRatingQualities` and `RefreshTasteProfile`. Their verbs describe different roles. Use `Rating#accept_quality_set!(assessment:, expected_head:, scoring_version:)`, `Film#apply_initial_qualities!(assessment:, expected_head:, acceptance_version:)` and `TasteProfile#publish_revision!(synthesis:)`. These actions retain their owning domain and existing acceptance rules. Relabel new application-facing uses of the legacy eval names, including associations, operator labels and test helpers, while preserving compatibility at the stored and deployment boundaries.

Increment 1A mapped the renamed models and associations to the original physical names so pre-1A and 1A releases could overlap. Increment 1B replaced those mappings with Rails conventions and renamed the existing PostgreSQL tables and provenance columns in place. Job classes, serialized IDs, queues, concurrency keys, schedule and event contracts remained stable during the naming changes. The assessment services and their in-process callers can change together. [Production schema changes](development.md#production-schema-changes)

- Preserve row identities, ownership, nullability, uniqueness, checks and composite provenance. Registry's association uses the same-film composite link. Ratings scores use the same-rating composite link. At the 1B rename, Profile revisions used a unique synthesis link and same-profile composite foreign key. Slice 4D retired this relationship after observation. Preserve existing delete behavior and indexes. [Registry schema](../db/migrate/20261029130000_create_film_quality_catalogue.rb) · [Rating assessment schema](../db/migrate/20261107120000_create_rating_quality_evals.rb) · [Profile schema](../db/migrate/20261108110000_create_taste_profiles.rb) · [Empty profile constraints](../db/migrate/20261204100000_allow_insufficient_taste_profile_evidence.rb)
- At 1B the score-source trigger, Ratings history SQL and catalogue extractor used the renamed identifiers. Slice 4C removed the trigger. Ratings now uses set identities throughout Ratings history. The 1B migration replaced the trigger function inside the rename transaction. The extractor keeps its existing SQLite snapshot contract. [Score-source trigger](../db/migrate/20261204123000_add_score_source_to_rating_qualities.rb) · [History query](../app/services/ratings/quality_scoring/rating_quality_changes.rb) · [Catalogue extraction](../script/film_knowledge/extract.sql)
- For the 1B rename, keep historical JSON, telemetry and event contracts readable. Inherited evidence keys refer to original row IDs. Historic trace attribute names and snapshot format can keep their existing spelling. Keep the Registry policy and any historical experiment inputs pinned to their original content. Keep the emitted `:unrecorded_evaluation` failure reason for operational diagnostics. A change to these interfaces needs a separately justified compatibility contract. The rename itself preserves acceptance, ranking, scoring and failure behavior.

### Slice 4D conventions

Jobs name the capability and its scope. A single rating and a viewer’s applicable ratings both use `ScoreRatingQualities`. Scheduled work belongs to GoodJob. Ratings scoring reports `scored` or `already_scored`. Preserve older telemetry as recorded. Requests identify outstanding journal generations or publication targets. Preserve historical execution names and keep inference acquisition, interpretation and acceptance separate. [Operations, models, policy assets and exceptions](ai_artefact_cutover_design.md#workload-comparison-for-4d)

## Foundation AI and RubyLLM

Foundation owns shared native client configuration and telemetry under `Foundation::AI`. Use uppercase `AI` for the acronym in new Ruby constants and lowercase `ai` in paths and SQL. Rails applies the namespace inflection at the Foundation path. Product domains own specialist classes, model selection, prompts, questions, schemas, workload limits, evidence, interpretation, proposals and acceptance.

RubyLLM 2.2.3 is pinned and provides the native `RubyLLM::Agent` and `RubyLLM::Judge` classes. Foundation configures credentials, minimal safety settings, the Jev price and metadata-only tracing. RubyLLM owns transport, lifecycle and token accounting. Increment 3 completed the production migration. Keep `ProviderRequest` available to TMDB, Wikidata, Wikipedia and any existing client that still needs it. [Implementation and operations](ai_maintainer_reference.md#foundation-ai)

### AI integration conventions

Prefer native RubyLLM capabilities for provider communication, typed results, accounting and instrumentation. Keep application policies independent of provider implementations. Isolate missing library capabilities in narrow compatibility utilities that can be removed independently. Document the condition for removing each utility and review it on dependency upgrades. Use behavioural regression tests at the normal application and provider boundaries to verify that upgrades preserve the guarantees Glutton relies on. [TypeSafe compatibility and upgrade checks](rubyllm_typesafe_compatibility.md)

## Technical execution persistence

The deployed Foundation execution, attempt and content schema remains available for historical investigation and account deletion replay. PR #222 stops recording new technical rows. Durable pre-dispatch admission, monetary reservations and customer-level attribution are outside current requirements. Domain proposal provenance and native telemetry provide current visibility without additional usage persistence. [Maintainer reference](ai_maintainer_reference.md#persistence-and-recovery)

## Film Analysis workflow

Film Analysis owns durable readiness, submissions, review, acceptance and publication. Each public capability explicitly supplies shared evidence or compatible contributions to its operations. A specialist or deterministic step can use earlier validated contributions and can complete with zero or several model invocations. Distinguish producer validity and compatibility, consumer acceptance and editorial approval of exact versions. A new editorial requirement changes the affected inputs. Preserve compatible submissions across rejection or downstream failure. Readiness can advance work only within an authorised scope and budget. Share infrastructure only for demonstrated needs. Design scheduling and recovery in Increment 7 against the first hybrid workflow. Keep native inference telemetry correlated with the business operation. [Film Analysis workflow](film_analysis_proposal.md#deterministic-hybrid-workflow)

## Increment 3 behavioural parity

Verify actual provider requests, technical response integrity, applicable policy and domain acceptance with configured synthetic transport. Registry and Ratings use native typed probability judgments with complete expected answers and verified model identity. Profile uses native Responses formatting with its strict schema, output cap and explicit no-storage option. Preserve released policy evidence and accepted history when transport formatting changes. Retain response validation where a native accessor loses information needed for correctness. [TypeSafe checks](rubyllm_typesafe_compatibility.md) · [Maintainer reference](ai_maintainer_reference.md#native-profile-synthesis)

## Production observability

Honeycomb receives metadata-only native inference and business operation traces for all three workloads through shared OpenTelemetry. The maintainer accepted the hosted verification and its documented limits. The legacy Langfuse exporter and connectivity diagnostic are retired. Historical Foundation technical records remain available. Increment 6 retains a separate decision on evaluation and experimentation tooling based on the representative evaluation suite. [Hosted verification](ai_maintainer_reference.md#increment-3c-hosted-verification)

Develop Film Analysis instrumentation alongside the workflow. Use the four- and fifty-film validation stages to learn Honeycomb, investigate workflow and provider efficiency, and establish operational queries. Create reusable boards and alerts once the validation runs demonstrate an operational need. [Film Analysis validation](film_analysis_proposal.md#validation-and-rollout)

## Forward-only AI policy versions

Assign a new version to every effective policy change. Released versions are immutable, and versions advance monotonically within each independently versioned policy. The artefact slices establish authoritative versions for the independently owned inference and deterministic policies. Compatibility also depends on exact inputs and coverage. Keep exact input, version and necessary provenance on new artefacts. Observed membership carries no processing history. Use version identifiers for compatibility without adding a parallel fingerprint system. Profile inference v2 and processing v1 have separate ownership. Observed publications retain only business history. Missing lineage alone never schedules work.

**Triggers and processing are separate.** Journal dispatch, authorised manual refresh and policy reconciliation all invoke the same Profile operation. No trigger can bypass producer compatibility. A changed Wikipedia revision schedules nothing, but the next invocation must consider it even with identical journal text. Initial absence of evidence remains a no-op.

**Evidence sufficiency is versioned policy.** `JournalEvidence` applies the specialist’s current minimum to current journals. Keep cardinality thresholds out of storage and historical classification. An inference link identifies generated work, even a no-pattern result. A recorded processing version without inference identifies clearing. An observation lacks both and makes no assertion about its original processing. Synthetic changes to the minimum must preserve all three histories.

**Incremental processing stays within the inference policy.** The producer first resolves a compatible result. On a miss it can carry forward conclusions only if their producing inference meets the current policy, model and evidence requirements. Otherwise it starts with all eligible evidence. A new journal under the same policy can extend a previous result. A changed inference policy requires reconstruction even when that journal arrives at the same time. The identity of the latest publication, downstream interpretation and acceptance versions have no independent effect on inference compatibility. Apply this per specialist in future workflows.

Persist what each operation produces. Use immutable same-owner associations for inputs and record transformed values and validated mappings where they differ. Preserve the accepted projection and its historical references independently of retiring old processing infrastructure.

| Version | Effective behaviour |
| --- | --- |
| V1 | Initial policy |
| V2 | Revised policy |
| V3 | Further revision |
| V4 | Republished V2 behaviour |

Restoring V2 behaviour after V3 is a new V4 release, even when its instructions and schema reproduce V2. Authorised reconciliation to V4 resolves dependencies under the active contract. A V2 result retains its original version. Automatic historical restoration and policy-aware historical current-state selection are superseded options for Ratings.

Version the effective contract independently of its file layout. Small policies can live directly in the owning Ruby operation. [Policy ownership and validation](ai_artefact_implementation_plan.md#d2--idempotent-ownership-and-compatible-reuse)

Keep Registry judgment, Ratings journal and Profile evidence, Glutton Profile inference and each future Film Analysis specialist policy independently versioned. Independently version deterministic selection, assessment composition, synthesis processing and scoring when their results have distinct lifecycles. New shapes use exact policy versions by default. Each owner decides which accepted results and dependencies a policy change affects. Publishing a replacement Glutton Profile continues to initiate the appropriate rating quality scoring.

Keep emergency infrastructure and application rollback available. Preserve policy progression where recovery allows it. If recovering a release with policy changes, account explicitly for which policies the running processes can use, which work was admitted and which outcomes can safely be accepted. Investigate policy immutability, progression and publication safeguards in the corresponding increments.

## Domain-owned AI reconciliation

Deploying a policy makes it available to current workflows. Historical reassessment requires explicit authorisation. An accepted result stays available until a valid replacement is accepted. The owning domain determines which previously accepted results need reconciliation.

When an operator authorises asynchronous reconciliation of saved user results after a prompt or policy change, queue eligible work for the next available worker. A periodic sweep can recover pending work or handle routine background changes. It should not determine when the authorised operation starts. Preserve retry protection, evidence provenance and the owning domain’s acceptance rules.

| Responsibility | Owning domain decision |
| --- | --- |
| Provenance | Identify the instructions, policy, configuration, model and evidence used by the existing result. Retain links to reused evidence. |
| Compatibility | Each producer resolves its own result against supplied dependencies, scope, version and coverage. |
| Reconciliation | Authorise scope and admit otherwise eligible records. Use ordinary domain populations and coarse applicability for Ratings scoring. Jobs resolve actual dependencies. |
| Acceptance | Decide when a replacement can supersede an accepted result. Preserve the current result until its replacement qualifies. |

RubyLLM supplies technical execution metadata and usage, and each domain owns its persisted artefact provenance. Domain requests represent outstanding business work where required. GoodJob owns scheduling and attempts. Producers resolve compatible artefacts across executions, and the domain accepts results. ActivityMonitoring provides operational visibility. The plan retains operator and job entry points. Ordinary scheduled dispatch may recover explicitly requested work. Missing new-format lineage cannot independently admit legacy records. [Planned reconciliation](assessment_reruns.md#artefact-reconciliation)

- **Registry** owns film-quality compatibility and any future editorial reassessment of accepted qualities. Initial attribution remains an initial-only operation.
- **Ratings** owns the applicability of the journal and profile evidence policies, evidence reuse, reconciliation and score-set acceptance. Glutton Profile has its own inference compatibility, refresh eligibility and publication rules within Ratings. [Operator commands and recovery](assessment_reruns.md#assessment-policy-changes)
- **Film Analysis** will own when source, instruction or policy changes reopen analytical work, how changes propagate, and which accepted knowledge or brief revisions can be superseded. [Film Analysis proposal](film_analysis_proposal.md#deterministic-hybrid-workflow)

## Domain assessments, acceptance and accepted history

Orchestration is the public capability surface. It admits work, resolves and passes dependencies explicitly, and calls a separate business acceptance operation. Keep policy-bearing sequencing with its owner, including Ratings’ journal-first assessment. Group constituent operations and native specialists with each capability. [Artefact layers](ai_artefact_implementation_plan.md#d1--artefacts-define-useful-boundaries) · [Workload diagrams](ai_artefact_cutover_design.md#explicit-orchestration)

Persist Registry and Ratings judgments and assessments independently before atomic set acceptance. Each assessment makes its own selection or composition decisions. A viewer-owned `TasteProfile` may have committed `TasteProfileInference` records before its first published revision. The specialist enforces the full inference contract. Each inference keeps its complete private journal and context snapshot, including retained entries. Incremental requests can use compatible inference even when publication failed. A new inference policy starts from all eligible evidence without earlier conclusions. `BuildTasteProfileSynthesis` derives publication fields in memory. An unchanged, compatible submission preserves the published revision, original citations and scoring state.

Business acceptance is an atomic owning-domain action. Verify live inputs and applicable accepted coverage against the current head under the owning lock, reject stale work and link each newly generated accepted state to its originating assessment or applicable inference, retaining the processing version for deterministic publication. Future publication safeguards must prevent superseded policies and incompatible concurrent work from overwriting newer accepted results. Keep chronological acceptance wherever it satisfies domain requirements. Make duplicate submissions, retry after partial execution, supersession and policy changes explicit. Shared conventions do not require identical table structures or uniform editorial decision rules. Preserve the latest valid accepted state when work fails. Business values, required evidence, historical identities and authoritative reads survive migration. Historical execution or decision details that were never recorded remain unknown.

Preserve useful new inference and interpretation results independently, including unapplied work. Retire superseded processing formats once consumer analysis, business-state comparison and recovery rehearsal support removal. Derive lineage through owning artefacts. Require a demonstrated integrity or performance benefit for redundant references. Never infer missing history or run inference to fill gaps. Document layers, explicit orchestration, recovery and storage in the owning slice. [Retention decisions](ai_artefact_cutover_design.md#retirement-decisions-for-ratings-and-profile)

| Domain | Accepted-state direction |
| --- | --- |
| Registry quality attribution | The cutover observed existing memberships once and retired redundant links and legacy processing. Generated sets reference an assessment with a required judgment. Keep initial admission and category limits. Future catalogue-wide reattribution with Film Analysis and revised vocabulary requires explicit scheduling. |
| Ratings quality scoring | Ordered observed and generated sets preserve signed contributions, precise sources and current authority. Only generated sets have an assessment and scoring version. Resolve today's evidence and conditional Profile dependencies on admitted work. |
| Glutton Profile | Preserve immutable revisions, preview linkage, citation offsets and latest published revision behavior, including deterministic empty outcomes and the transactional scoring request. The cutover retired pre-existing syntheses after verifying summaries, references and citations. New revisions record the processing policy and link directly to inference when used. Keep private evidence ownership and deletion behavior. |

## Conventional AI evaluations

Reserve evaluation terminology for performance measurement. Use RubyLLM evaluation capabilities where appropriate to run representative reference cases, apply semantic criteria and deterministic assertions, and detect regressions across model or policy changes. A deterministic application test checks program behavior. Structured output validation checks a result's shape and contract. An evaluation measures quality across cases. Business acceptance decides which particular domain result becomes authoritative. Independent editorial review examines specific evidence and analytical or publication artifacts. Each has its own result and can use an appropriate Judge or deterministic check. [RubyLLM evaluations](https://rubyllm.com/evaluations/)

Keep approved, reproducible evaluation inputs and criteria, expected outcomes where available, configuration versions and limits, and comparable results. Keep private or licensed datasets in approved storage. Review evaluator agreement and uncertainty before making an evaluation a release gate. Live tests and provider spend require separate authorization.

## Implementation sequence and verification gates

Increment 1A established the application terminology on the legacy schema. Increment 1B aligned the production database names with those concepts. Use the assessment and storage crosswalk above to scope the owning work. Increments sequence the work. Registry and Ratings still own changes to their respective records and acceptance rules.

| Increment | Independently verifiable completion |
| --- | --- |
| 1A. Application terminology | Complete. Established the renamed models, services, application interfaces and Admin presentation and verified autoloading, deployment overlap, existing queued jobs, history, fallback trigger, snapshot compatibility and unchanged prompts and policies on the legacy schema. |
| 1B. Coordinated physical storage rename | Complete. Replaced the transitional mappings and verified dependencies, direct SQL, the trigger, recovery and reversible DDL in a single coordinated maintenance window. |
| 2. Foundation AI, RubyLLM adoption and technical execution persistence | Complete. Verified native specialists with provider doubles, durable invocation and attempt boundaries, private content handling and shared OpenTelemetry while preserving the existing production entry points and traces. |
| 3A. Registry film quality assessment | Migrate first to a native judge and prove wire, failure, limits, evidence, acceptance and accounting parity. Complete. Deterministic parity, controlled local verification, production import and assignment, durable accounting and hosted privacy checks passed. [Verification scope](ai_maintainer_reference.md#increment-3a-verification) |
| 3B. Ratings quality assessment | Complete. Native journal and profile judgments share the assessment allocation. Existing policy comparison, reuse, provenance, chronological acceptance and reconciliation continue. Local parity, the production job and score application, execution accounting, hosted privacy and synthetic data cleanup passed verification. [Verification scope](ai_maintainer_reference.md#increment-3b-verification) |
| 3C. Profile synthesis | Complete. Native OpenAI Responses preserves the v2 evidence policy, accepted provenance and transactional reassessment. PR #222 adopted the native wire envelope and simplified Foundation across all three workloads. The maintainer accepted bounded local and hosted verification before the diagnostic retirement. [Synthesis and verification](ai_maintainer_reference.md#increment-3c-hosted-verification) |
| 4A. Contract, inventory and cutover design | Complete. The approved specification and cutover design established the implementation and rollout gates for Slices 4B–4E. [Specification](ai_artefact_implementation_plan.md) · [Slice 4A design](ai_artefact_cutover_design.md) |
| 4B. Registry attribution lifecycle | Deployed. Independent judgments and assessments precede atomic set acceptance. Initial-only admission continues. [Production outcome](operations/registry_attribution_cutover.md#production-outcome) |
| 4C. Ratings scoring lifecycle | Deployed. Judge-owned question scopes, independent batches, resolved evidence and atomic head replacement. Correlate the accepted set as well as its assessment. [Production verification](operations/ratings_scoring_cutover.md#production-outcome) passed at both gates. |
| 4D. Glutton Profile synthesis lifecycle | Independent inference, non-persistent synthesis, atomic publication and scoring, Registry and Ratings naming. [Deployed and verified](operations/profile_cutover.md#production-outcome). |
| 4E. Cross-workload verification and closeout | Complete. The reviewed corrections deployed at `b6a25717`. The [decision matrix](ai_artefact_implementation_plan.md#11-decision-traceability-at-completion) records the accepted evidence and deliberate workload differences. |
| 6. Conventional AI evaluation infrastructure | Planned next. Run deterministic assertions and an approved, representative evaluation suite through its normal entry points. Verify data permissions, criteria, reproducibility, reported limitations and separation from domain acceptance. |
| 7. Film Analysis | Planned separately after evaluation. Establish domain-owned intake, scheduling, exact dependency and editorial contracts for the hybrid workflow before starting the four-film pilot. Apply pilot and rollout gates in the [Film Analysis proposal](film_analysis_proposal.md#validation-and-rollout). |

Before each increment, create the appropriate [working record](task_template.md), name the owning domain or supporting area, record the nearest existing entry point and intentional differences, and set acceptance criteria and rollback boundaries. As each increment completes, update the [AI maintainer reference](ai_maintainer_reference.md) to reflect implemented behavior and the [implementation plan](implementation_plan.md#ai-standardisation-and-film-analysis) to show the next step.

## Decisions to resolve in the owning tasks

- Agree production content retention before enabling any workload capture. Verify hosted trace ingestion and queries when changing the production telemetry path.
- Choose storage and migration baselines for each new domain’s actual acceptance and versioning needs. Keep old histories interpretable and verify current reads against the existing contracts.
- Evaluation work needs approved representative cases, budgets and criteria. Film Analysis model design and rollout remain in its [separate proposal](film_analysis_proposal.md).
