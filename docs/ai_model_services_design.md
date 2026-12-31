# AI model services design

This document describes the implemented AI service patterns. Domain assessments and syntheses use their agreed application and storage names. New native RubyLLM specialists use the configured native client. The [AI standardisation plan](ai_architecture_standardisation.md) governs the agreed terminology, native RubyLLM integration and delivery sequence. The [maintainer reference](ai_maintainer_reference.md) describes current configuration and operations. The [Film Analysis proposal](film_analysis_proposal.md) covers its separate domain and workflow.

AI workflows assess or synthesise versioned evidence and may persist a proposed result. The owning domain defines whether and how it becomes authoritative.

## Planned artefact lifecycle

The proposed capability service admits the request and passes resolved evidence and intermediate artefacts explicitly between producers. Each operation owns compatibility with its inputs and versioned policy. The native specialist owns model interaction. Registry and Ratings independently persist judgments and assessments before accepting whole sets through a distinct business operation. A viewer’s `TasteProfile` independently owns its `TasteProfileInference` and validated `TasteProfileSynthesis` before atomic revision publication and reassessment. An identical journal resubmission can preserve inference, synthesis and publication together, including their original evidence and citations. Profile availability comes from its authoritative revision. [Specification](ai_artefact_implementation_plan.md) · [Service contracts and diagrams](ai_artefact_cutover_design.md#explicit-orchestration)

Domain requests track outstanding work when the capability needs them. GoodJob tracks scheduling and attempts. Independently persisted artefacts survive failures for reuse on eligible executions, and ActivityMonitoring reports operational outcomes. [Work management and recovery](ai_artefact_cutover_design.md#work-management-and-recovery)

Registry implements this sequence in 4B and scoring in 4C. Independent Profile synthesis remains planned for 4D.

## Service names

Name each AI workflow for the domain outcome it produces. “Glutton Profile” is the viewer-facing name for a personal taste profile.

| Service | Owner | Input and outcome | Status |
| --- | --- | --- | --- |
| **Film quality attribution** | Registry | Assesses film evidence against the quality vocabulary and selection rules to determine which qualities apply to the film. | Initial assignment implemented using existing source context. |
| **Rating quality scoring** | Ratings | Scores a film’s accepted qualities for one viewer’s saved rating, using its journal, the viewer’s published Glutton Profile and the rating fallback. | Implemented. |
| **Taste profile synthesis** | Ratings | Synthesises recurring preferences across the viewer’s film journals into a Glutton Profile revision. | Implemented. |

An assessment examines domain evidence and proposes conclusions. The operation performing it may use multiple model invocations, reuse earlier execution results or complete deterministically. The journal and profile evidence checks belong to rating quality scoring and each has its own question policy. Reserve **evaluation** for performance measurement. Preserve required business evidence through the owning cutover. Retire obsolete processing formats after verification. [Agreed terminology](ai_architecture_standardisation.md#agreed-terminology) · [Current reruns](assessment_reruns.md)

Before implementing or changing an AI pipeline, map its entry point, assessment or synthesis, configured client, persisted proposal and accepting aggregate to the roles below in the working task. Compare the mapping with the nearest existing workflow. Record intentional differences in input, evidence, application, failure retention, retry policy and traces. Resolve unclear ownership before writing code.

## Roles

Capture evidence → assess or synthesise → validate → record the proposal → apply or publish describes conceptual responsibilities. Evidence preparation may remain in a coordinator or a small supporting object. Response validation and interpretation normally remain with the domain operation. Keep contracts specific to the domain's needs. [Responsibility-based naming](architecture_brief.md#service-organisation-and-naming)


| Role | Owns |
| --- | --- |
| Orchestration service | The domain entry point. Loads the subject and current evidence, checks access and eligibility, and coordinates assessment, freshness checks, locking, transactions, recording and application. Names the workflow by its outcome, such as `ScoreRatingQualities`. |
| Assessment/generation operation | Builds the provider-facing input from captured evidence, owns domain questions or synthesis instructions, and produces a completed, validated result. Interprets answers through domain rules. Handles deterministic paths such as baseline scoring or clearing a profile with no notes. Receives a provider collaborator so tests can supply stubbed responses. |
| Configured client | Owns provider authentication and transport, including timeout and retry defaults. Shared adapters can also handle reusable protocol parsing and provider-wide limits. The assessment owns workflow-specific request settings, the expected result shape, and domain failures. |
| Persisted domain proposal | Registry selection and Ratings interpretation each link to independent judgments. `TasteProfileSynthesis.record!(taste_profile:, generation:)` still records the Profile request and validated result together. |
| Aggregate | Owns applicability and the named application action. `Film` applies film qualities, `Rating` applies rating scores, and `TasteProfile` publishes profile revisions. The orchestration service coordinates recording and application in one transaction when required. |
| Accepted state | Owns the durable product outcome and its invariants. Links to its originating assessment or synthesis where available. Stores applied values and the source versions needed for product reads and refresh. Retain prior accepted results when the domain needs history. |

Reuse the configured client directly when its SDK or shared transport already supports the call. The specialist supplies the inference settings and schema. The assessment supplies evidence and interprets the validated result. The configured client owns authentication, transport, timeout and retry defaults. Add an adapter only for a concrete provider capability the configured client lacks, and record the approved difference from the closest workflow before implementing it.

Native Agents and Judges declare model, provider, protocol, policy and any task-specific inference settings. Keep effective policies and schemas beside their specialist. Business services own execution orchestration, evidence, workload bounds, interpretation and acceptance. Validate the response contract before applying domain rules. Transport and accounting run through native RubyLLM.

## Lifecycle and failure handling

The service captures the minimum inputs the assessment needs, including authoritative versions and access scope. Call the provider outside write locks. Before applying the result, acquire the owning lock and re-read the inputs and any current result that could have changed. Reject stale work. Profile synthesis still saves the completed proposal and publication atomically. Only successfully produced results become artefacts. Each producer validates its own output. Consumers check applicability and fail explicitly on upstream violations. Use individual GoodJob executions for technical failures. The result records what applied. Define how application failures surface and how recovery affects the existing result. Job retries, duplicate delivery, unchanged input, and a provider timeout with uncertain billing need explicit outcomes in the task.

## Evidence and configuration

Keep the effective structured request evidence in `input`, with its phase and non-secret settings. Most recent Profile requests record the native render. Judgment inputs describe state, typed questions and source identity. The Registry judgment records the model separately. For Registry, keep validated support in the judgment and decisions in assessment `output`. Rating judgments retain probabilities and provenance. Interpretation stores decisions and origins. Reused evidence retains its original provenance. Record available native usage and estimate for completed work, leaving unknown cost absent or null.

## Prompt versions

Native Judges and Agents own model settings. Specialists own instructions, questions and schemas. Interpretation belongs to the operation producing that result, and mutable domain inputs stay with their models. Prefer Ruby for small policies. When a longer prompt or schema benefits from a separate asset, keep numbered files beside the specialist and select the active version there. Each family has its own version sequence. A file move alone leaves the version unchanged.

| Prompt family | Versioned assets | Recorded version |
| --- | --- | --- |
| Taste profile synthesis | [v1 instructions](../app/services/ratings/taste_profiling/taste_profile_prompt_v1.txt), [v1 schema](../app/services/ratings/taste_profiling/taste_profile_schema_v1.json), [v2 instructions](../app/services/ratings/taste_profiling/taste_profile_prompt_v2.txt), [v2 schema](../app/services/ratings/taste_profiling/taste_profile_schema_v2.json) | `TasteProfileSynthesis.output.synthesis.prompt.version` |
| Rating quality scoring · journal evidence check | [v1 policy](../app/services/ratings/quality_scoring/score_rating_qualities/check_journal_evidence_v1.json), [v2 policy](../app/services/ratings/quality_scoring/score_rating_qualities/check_journal_evidence_v2.json) | `RatingEvidenceJudgment.inference_policy_version` for journal batches |
| Rating quality scoring · profile evidence check | [Question policy](../app/services/ratings/quality_scoring/score_rating_qualities/check_profile_evidence_v1.json) | `RatingEvidenceJudgment.inference_policy_version` for Profile batches |
| Film quality attribution · initial assignment | [Question policy](../app/services/registry/quality_management/assign_initial_film_qualities/film_quality_judge.rb) | `FilmQualityJudgment.inference_policy_version`. Observed sets have no inference policy |

Assign a new version to every effective policy change and keep released versions immutable. Register each new version in the owning operation and verify its request and recorded provenance in the same PR. Restoring V2 behaviour after V3 publishes V4. Emergency application and infrastructure rollback remain available. [Forward-only policy versions](ai_architecture_standardisation.md#forward-only-ai-policy-versions)

Inference, interpretation and scoring versions belong to their own operations. Reuse preserves original provenance. [Scoring reconciliation](assessment_reruns.md#assessment-policy-changes) selects authorised populations. Profile synthesis continues to compare policy content until 4D.

Glutton Profile [v2 instructions](../app/services/ratings/taste_profiling/taste_profile_prompt_v2.txt) and [v2 schema](../app/services/ratings/taste_profiling/taste_profile_schema_v2.json) require support from at least two films for each conclusion and add a short Home preview after the full narrative and anchored conclusions. The published revision exposes the validated preview from its linked immutable synthesis. Incremental synthesis and quality scoring use the full narrative. A completed synthesis with no qualifying pattern publishes an empty narrative and preview with the assessed evidence intact. A new journal entry can then be compared with every current note.

## Tracing and privacy

Application and domain code report business operations, outcomes, correlation and operational metadata through ActivityMonitoring. The shared interface owns current-operation resolution and availability. Business metadata stays with the intended operation even during native model instrumentation. [Application observability convention](architecture_brief.md#application-observability) Expected supersession uses the same business outcome across Registry assignment, Ratings scoring and profile synthesis. A technically successful synthesis can be rejected by Ratings without marking the operation span as an error. Expected-failure classification preserves the existing exceptions, worker recovery and accepted state. Technical failures and unexpected application failures still mark the relevant operation as an error. Link business operation and native invocation spans by trace ancestry. Record the business operation UUID and correlation reference on the originating inference record or combined Profile proposal. Link spans to the persisted assessment or synthesis, and include model and usage on generation spans. Keep credentials, private notes and private model payloads out of trace attributes and exception details. Any payload capture must follow the domain's explicit privacy policy.

## Verification

Use stubbed provider responses to verify input and output boundaries, result linkage, invalid responses, stale inputs, duplicate application, and rollback or failure retention. For a migration, compare the actual native transport request against the previous contract, then verify delivery, technical execution and domain acceptance as distinct outcomes. Keep native usage metadata and distinguish unknown prices from zero. Run model I/O with the configured client outside domain publication transactions. Verify deterministic and local rejection paths avoid dispatch. Use the workload itself with synthetic inputs for approved local inference and hosted verification. Confirm the worker, persisted outcomes, trace correlation, privacy and cleanup before retiring any diagnostic it replaces. Use in-memory spans to verify hierarchy, metadata and privacy. Exercise the workflow's actual service entry point and its model application rules. Live provider calls and hosted trace export require their own authorization and verification.

## Reference implementations

- **Rating quality scoring.** [ScoreRatingQualities](../app/services/ratings/quality_scoring/score_rating_qualities.rb) supplies the current inputs and checks to [AssessRatingQualities](../app/services/ratings/quality_scoring/score_rating_qualities/assess_rating_qualities.rb). [AcceptRatingQualityScores](../app/services/ratings/quality_scoring/score_rating_qualities/accept_rating_quality_scores.rb) receives the persisted proposal and expected head. Only the set, members and pointer commit together.
- **Film quality attribution.** [AssignInitialFilmQualities](../app/services/registry/quality_management/assign_initial_film_qualities.rb) passes explicit evidence to [ObtainFilmQualityJudgment](../app/services/registry/quality_management/assign_initial_film_qualities/obtain_film_quality_judgment.rb), the resolved judgment to [AssessInitialFilmQualities](../app/services/registry/quality_management/assign_initial_film_qualities/assess_initial_film_qualities.rb), then the assessment and admission context to [AcceptInitialFilmQualities](../app/services/registry/quality_management/assign_initial_film_qualities/accept_initial_film_qualities.rb). [Film](../app/models/registry/film.rb) owns the mutation.
- **Taste profile synthesis.** [RefreshTasteProfile](../app/services/ratings/taste_profiling/refresh_taste_profile.rb) delegates to [GenerateTasteProfile](../app/services/ratings/taste_profiling/generate_taste_profile.rb), which invokes a native [TasteProfileSpecialist](../app/services/ratings/taste_profiling/taste_profile_specialist.rb) through native Agent construction. The specialist checks explicit completion and the declared response structure using native result metadata and parsing. Ratings validates the result and citations after successful technical execution. [TasteProfileSynthesis](../app/models/ratings/taste_profile_synthesis.rb) records the completed synthesis. The [TasteProfile](../app/models/ratings/taste_profile.rb) parent publishes the revision. Each immutable [TasteProfileRevision](../app/models/ratings/taste_profile_revision.rb) owns the applied profile text and retains its synthesis link. The refresh service compares saved notes per film.

The three implemented workflows have distinct persistence rules.

| Capability | Composition and persistence |
| --- | --- |
| Film quality attribution | The judgment owns the effective inference input, normalised probabilities, version, correlation and usage. A linked assessment stores selection and freshness evidence. The accepted set owns the members. Observed membership has no inference provenance after verified retirement. |
| Rating quality scoring | Journal precedence and conditional Profile acquisition belong to `AssessRatingQualities`. Both checks resolve complete evidence against current scope. `Rating` applies scores only after freshness checks. |
| Taste profile synthesis | `DispatchPendingProfileRefreshes` queues work for debounced journal requests. `ReconcileProfilePolicies` queues stale profiles and pending evidence immediately. `RefreshOwnTasteProfile` authorises and queues a superuser’s own refresh. All three use `RefreshTasteProfileJob`, which rechecks manual authorisation and delegates to `RefreshTasteProfile` for evidence, synthesis and publication. `GenerateTasteProfile` uses `NoteComparison` and validates generated citations. The synthesis, profile revision and rating quality reassessment request commit atomically. A failure preserves the last good revision. |

The native workloads share RubyLLM transport, native usage and metadata-only tracing. Workload rules vary with the outcome and evidence.

| Workload | Admission and provider contract | Acceptance and accounting |
| --- | --- | --- |
| Registry attribution | System-owned native judgment with an evidence byte limit. Validates the raw answer contract and verifies the returned Jev model before pricing. | Only completed judgments and selections persist. Film accepts an eligible result in a separate transaction. |
| Ratings scoring | New batches share the invocation UUID. Reused answers retain original provenance. | Commit each judgment and the interpretation separately. Retain completed work through downstream failure. |
| Profile synthesis | One viewer-owned Responses call when needed. Checks the existing evidence size and strict response contract within bounded transport. Resolved models and provider usage remain observable when returned pricing is unknown. | The synthesis, revision and reassessment commit together. Native inference spans can record technical success even if domain validation or supersession prevents publication. |

Ordinary inference uses zero automatic retries. Domain recovery runs from the owning workflow. Verification uses deterministic synthetic transport through each normal entry point, then a separate bounded local and hosted check that verifies delivery, accepted state, correlation, privacy and cleanup. Hosted verification and its accepted reporting limits for all three workloads are recorded in the [maintainer reference](ai_maintainer_reference.md#increment-3c-hosted-verification).

`CheckJournalEvidence` returns a complete batch. `CheckProfileEvidence` returns original batches keyed by quality. Each accepts only provider output satisfying the native response contract. `RatingQualityAssessment` validates its own decision coverage and dependency identities. The assessment exposes resolved source and determination per quality. `RatingQualityScores` receives them alongside the rating value and owns only the signed weights. As in Registry, scope native error translation to the Judge call. Invalid native results fail the response contract. Local defects propagate. [Scoring rules](ratings_scoring_design.md#score-sources)

An incremental Glutton Profile assessment can use a `previous_profile_basis`. The saved synthesis `basis` identifies the previous profile revision and the journal changes considered during the refresh.
