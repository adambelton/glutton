# AI model services design

This document describes the implemented AI service patterns. Domain assessments and syntheses use their agreed application and storage names. New native RubyLLM specialists use the technical execution boundary in `Foundation::AI`. The [AI standardisation plan](ai_architecture_standardisation.md) governs the agreed terminology, Foundation execution infrastructure and migration sequence. The [maintainer reference](ai_maintainer_reference.md) describes current configuration and operations. The [Film Analysis proposal](film_analysis_proposal.md) covers its separate domain and workflow.

AI workflows assess or synthesise versioned evidence and may persist a proposed result. The owning domain defines whether and how it becomes authoritative.

## Service names

Name each AI workflow for the domain outcome it produces. “Glutton Profile” is the viewer-facing name for a personal taste profile.

| Service | Owner | Input and outcome | Status |
| --- | --- | --- | --- |
| **Film quality attribution** | Registry | Assesses film evidence against the quality vocabulary and selection rules to determine which qualities apply to the film. | Initial assignment implemented using existing source context. |
| **Rating quality scoring** | Ratings | Scores a film’s accepted qualities for one viewer’s saved rating, using its journal, the viewer’s published Glutton Profile and the rating fallback. | Implemented. |
| **Taste profile synthesis** | Ratings | Synthesises recurring preferences across the viewer’s film journals into a Glutton Profile revision. | Implemented. |

An assessment examines domain evidence and proposes conclusions. The operation performing it may use multiple model invocations, reuse earlier execution results or complete deterministically. The journal and profile evidence checks belong to rating quality scoring and each has its own question policy. Reserve **evaluation** for performance measurement. Existing storage and historical JSON remain readable through explicit mappings and preserved payload keys. [Agreed terminology](ai_architecture_standardisation.md#agreed-terminology) · [Current reruns](assessment_reruns.md)

Before implementing or changing an AI pipeline, map its entry point, assessment or synthesis, configured client, persisted proposal and accepting aggregate to the roles below in the working task. Compare the mapping with the nearest existing workflow. Record intentional differences in input, evidence, application, failure retention, retry policy and traces. Resolve unclear ownership before writing code.

## Roles

Capture evidence → assess or synthesise → validate → record the proposal → apply or publish describes conceptual responsibilities. Evidence preparation may remain in a coordinator or a small supporting object. Response validation and interpretation normally remain with the domain operation. Keep contracts specific to the domain's needs. [Responsibility-based naming](architecture_brief.md#service-organisation-and-naming)


| Role | Owns |
| --- | --- |
| Orchestration service | The domain entry point. Loads the subject and current evidence, checks access and eligibility, and coordinates assessment, freshness checks, locking, transactions, recording and application. Names the workflow by its outcome, such as `ScoreRatingQualities`. |
| Assessment/generation operation | Builds the provider-facing input from captured evidence, owns domain questions or synthesis instructions, and produces a completed, validated result. Interprets answers through domain rules. Handles deterministic paths such as baseline scoring or clearing a profile with no notes. Receives a provider collaborator so tests can supply stubbed responses. |
| Configured client | Owns provider authentication and transport, including timeout and retry defaults. Shared adapters can also handle reusable protocol parsing and provider-wide limits. The assessment owns workflow-specific request settings, the expected result shape, and domain failures. |
| Persisted domain proposal | Assessment and synthesis models use `record!` with the domain subject and named collaborator, such as `record!(rating:, assessment:)` or `record!(taste_profile:, generation:)`. They save captured requests in immutable `input` and the domain result and available provider responses in immutable `output`. They validate the evidence and expose assessed results to the owning aggregate. |
| Aggregate | Owns applicability and the named application action. `Film` applies film qualities, `Rating` applies rating scores, and `TasteProfile` publishes profile revisions. The orchestration service coordinates recording and application in one transaction when required. |
| Accepted state | Owns the durable product outcome and its invariants. Links to its originating assessment or synthesis where available. Stores applied values and the source versions needed for product reads and refresh. Retain prior accepted results when the domain needs history. |

Reuse the configured client directly when its SDK or shared transport already supports the call. The assessment supplies the workflow-specific request settings, schema and interpretation. The configured client owns authentication, transport, timeout and retry defaults. Add an adapter only for a concrete provider capability the configured client lacks, and record the approved difference from the closest workflow before implementing it.

Native Agents and Judges declare execution identity, model, provider, protocol and technical settings. Domain operations own instruction versions, evidence and request construction, question policies, schema requirements and domain acceptance. Ratings passes static v2 instructions and its schema to the profile Agent for one native generation. Registry and Ratings judgment operations supply dynamic typed questions to their Judges. Each uses the native API appropriate to its input while policy ownership stays with its domain. Provider compatibility protects technical acceptance at the wire boundary and supplies only the provider facts required by shared accounting.

## Lifecycle and failure handling

The service captures the minimum inputs the assessment needs, including authoritative versions and access scope. Call the provider outside write locks. Before applying the result, acquire the owning lock and re-read the inputs and any current result that could have changed. Reject stale work. When the workflow records completed proposals only, save the proposal and its application atomically. When a workflow retains failed or unapplied assessments, keep the proposal focused on the assessment. The result records what applied. Define how application failures surface and how recovery affects the existing result. Job retries, duplicate delivery, unchanged input, and a provider timeout with uncertain billing need explicit outcomes in the task.

## Evidence and configuration

Keep the structured requests actually sent in `input`, including their phase and non-secret provider settings. Keep received responses and validated decisions in `output`. Deterministic results have no provider requests. Reused evidence retains its originating assessment link. Store source versions so the evidence explains the applied result. The evidence must explain the saved result after the inputs or policy change. Keep scoring values and other product rules in the owning domain's models or model modules. Load non-secret model settings and request limits from configuration files such as `config/typesafe.json` and `config/taste_profile_synthesis.json`. Reuse the lifecycle pattern across domains while each domain retains its own assessment or synthesis model and result semantics.

Specialists declare model, provider, protocol and native inference settings. The executing service owns admission inputs and the workload allocation. The domain operation owns versioned instructions, questions, schemas, evidence and acceptance. Foundation owns shared connection defaults, execution accounting and scoped protocol compatibility. Use the checked-in configuration files for configurable values, and derive saved provenance from the limits applied to the call and the request passed to transport.

| Workload | Specialist and allocation | Effective provenance |
| --- | --- | --- |
| Registry attribution | `FilmQualityJudge` declares the native Jev model. `AssessInitialFilmQualities` owns the system workload limits and applies approved allocation overrides. | The assessment records the applied allocation, the model selected in the captured request, or the declared model for preflight, and any returned model and usage. |
| Ratings scoring | `JournalEvidenceJudge` and `ProfileEvidenceJudge` declare the native Jev model. `EvidenceJudgmentSession` shares one allocation across both judgments and any additional eligible call. | Each new assessment derives requested-model metadata from its captured request. Reused evidence retains the original configuration and policy. |
| Profile synthesis | `TasteProfileSpecialist` declares its Responses model, reasoning effort, output limit and native provider options. `GenerateTasteProfile` owns admission of the single invocation and supplies the evidence, instructions and schema. | The synthesis retains the admission byte limit, request-derived model, reasoning and output cap, the returned model and raw totals. Foundation separately records normalized usage and verified cost. |

## Prompt versions

Prompt assets follow the Terms of Service convention. Keep numbered files beside their consuming operation, list the versions in `VERSIONS`, and select the active version through `CURRENT_VERSION`. Each prompt family has its own version sequence.

| Prompt family | Versioned assets | Recorded version |
| --- | --- | --- |
| Taste profile synthesis | [v1 instructions](../app/services/ratings/taste_profiling/taste_profile_prompt_v1.txt), [v1 schema](../app/services/ratings/taste_profiling/taste_profile_schema_v1.json), [v2 instructions](../app/services/ratings/taste_profiling/taste_profile_prompt_v2.txt), [v2 schema](../app/services/ratings/taste_profiling/taste_profile_schema_v2.json) | `TasteProfileSynthesis.output.synthesis.prompt.version` |
| Rating quality scoring · journal evidence check | [v1 policy](../app/services/ratings/quality_scoring/check_journal_evidence_v1.json), [v2 policy](../app/services/ratings/quality_scoring/check_journal_evidence_v2.json) | `RatingQualityAssessment.output.question_policy.version` |
| Rating quality scoring · profile evidence check | [Question policy](../app/services/ratings/quality_scoring/check_profile_evidence_v1.json) | `RatingQualityAssessment.output.implicit_assessment.question_policy.version` |
| Film quality attribution · initial assignment | [Question policy](../app/services/registry/quality_management/assess_initial_film_qualities_v1.json) | `FilmQualityAssessment.output.question_policy.version` |
| AI connection check | [Instructions and input](../lib/ai_connection_check_v1.json) | Version on the diagnostic trace and generation |

Assign a new version to every effective policy change and keep released versions immutable. Register each new version in the owning operation and verify its request and recorded provenance in the same PR. Restoring V2 behaviour after V3 publishes V4. Emergency application and infrastructure rollback remain available. [Forward-only policy versions](ai_architecture_standardisation.md#forward-only-ai-policy-versions)

Saved proposals keep the version and request that produced them. Historical proposals retain their original labels or absent version metadata. Reused answers keep their original provenance. The [on-demand Ratings reconciliation](assessment_reruns.md#assessment-policy-changes) checks the synthesis policy for Glutton Profile syntheses and the two evidence policies for rating quality assessments. Ratings retains content comparisons and existing evidence reuse through Increments 3B and 3C. Increment 4 makes the policy version authoritative for compatibility. Historical policy selection and automatic restoration are outside the current Ratings requirements.

Glutton Profile [v2 instructions](../app/services/ratings/taste_profiling/taste_profile_prompt_v2.txt) and [v2 schema](../app/services/ratings/taste_profiling/taste_profile_schema_v2.json) require support from at least two films for each conclusion and add a short Home preview after the full narrative and anchored conclusions. The published revision exposes the validated preview from its linked immutable synthesis. Incremental synthesis and quality scoring use the full narrative. A completed synthesis with no qualifying pattern publishes an empty narrative and preview with the assessed evidence intact. A new journal entry can then be compared with every current note.

## Tracing and privacy

Application and domain code use ActivityMonitoring and its operation-level methods. The monitoring infrastructure owns OpenTelemetry, attribute keys, and propagation. Expected supersession uses the same business outcome across Registry assignment, Ratings scoring and profile synthesis. A technically successful synthesis can be rejected by Ratings without marking the operation span as an error. Expected-failure classification preserves the existing exceptions, worker recovery and accepted state. Technical failures and unexpected application failures still mark the relevant operation as an error. Correlate domain spans with native invocation spans and execution records through the business operation UUID. The legacy OpenAI connectivity diagnostic owns its Langfuse span fields and exporter configuration pending retirement. The shared observability interface has no vendor-specific dependency on that diagnostic. Link spans to the persisted assessment or synthesis, and include model and usage on generation spans. Keep credentials, private notes and private model payloads out of trace attributes and exception details. Any payload capture must follow the domain's explicit privacy policy.

## Verification

Use stubbed provider responses to verify input and output boundaries, result linkage, invalid responses, stale inputs, duplicate application, and rollback or failure retention. For a migration, compare the actual native transport request against the previous contract, then verify delivery, technical execution and domain acceptance as distinct outcomes. Preserve observed usage on responded failures and leave unverified pricing unknown. Run model I/O with the configured client outside domain publication transactions. Record technical admission failures with zero attempts and omit executions for deterministic domain paths. Use the workload itself with synthetic inputs for approved local inference and hosted verification. Confirm the worker, persisted outcomes, trace correlation, privacy and cleanup before retiring any diagnostic it replaces. Use in-memory spans to verify hierarchy, metadata and privacy. Exercise the workflow's actual service entry point and its model application rules. Live provider calls and hosted trace export require their own authorization and verification.

## Reference implementations

- **Rating quality scoring.** [ScoreRatingQualities](../app/services/ratings/quality_scoring/score_rating_qualities.rb) delegates to [AssessRatingQualities](../app/services/ratings/quality_scoring/assess_rating_qualities.rb), which combines the journal and profile evidence judgments. [RatingQualityAssessment](../app/models/ratings/rating_quality_assessment.rb) records the assessment and [Rating](../app/models/ratings/rating.rb) applies the scores in the same transaction. Duplicate or older candidates leave no new assessment or scores.
- **Film quality attribution.** [AssignInitialFilmQualities](../app/services/registry/quality_management/assign_initial_film_qualities.rb) delegates to [AssessInitialFilmQualities](../app/services/registry/quality_management/assess_initial_film_qualities.rb). [FilmQualityAssessment](../app/models/registry/film_quality_assessment.rb) retains failed assessments. Film applies the completed assessment to create authoritative [FilmQuality](../app/models/registry/film_quality.rb) associations.
- **Taste profile synthesis.** [RefreshTasteProfile](../app/services/ratings/taste_profiling/refresh_taste_profile.rb) delegates to [GenerateTasteProfile](../app/services/ratings/taste_profiling/generate_taste_profile.rb), which invokes a native [TasteProfileSpecialist](../app/services/ratings/taste_profiling/taste_profile_specialist.rb) through Foundation. A scoped Responses check runs after native HTTP error handling and verifies the raw envelope and supplied JSON schema before usage finalizes. Timeout enforcement stays in the transport adapter. Ratings validates the result and citations after successful technical execution. [TasteProfileSynthesis](../app/models/ratings/taste_profile_synthesis.rb) records the completed synthesis. The [TasteProfile](../app/models/ratings/taste_profile.rb) parent publishes the revision. Each immutable [TasteProfileRevision](../app/models/ratings/taste_profile_revision.rb) owns the applied profile text and retains its synthesis link. The refresh service compares saved notes per film.

The three implemented workflows have distinct persistence rules.

| Capability | Composition and persistence |
| --- | --- |
| Film quality attribution | AssignInitialFilmQualities captures stored source/vocabulary; AssessInitialFilmQualities executes judgments and deterministic selection. FilmQualityAssessment commits before the separately locked Film application, retaining failed or unapplied assessment evidence. |
| Rating quality scoring | `ScoreRatingQualities` captures current and reusable evidence. `AssessRatingQualities` combines the journal evidence check (`CheckJournalEvidence`) and the profile evidence check (`CheckProfileEvidence`). The assessment and the complete score set commit atomically. Failed or obsolete work leaves the last applied set intact. |
| Taste profile synthesis | `DispatchPendingProfileRefreshes` queues work for debounced journal requests. `ReconcileProfilePolicies` queues stale profiles and pending evidence immediately. `RefreshOwnTasteProfile` authorises and queues a superuser’s own refresh. All three use `RefreshTasteProfileJob`, which rechecks manual authorisation and delegates to `RefreshTasteProfile` for evidence, synthesis and publication. `GenerateTasteProfile` uses `NoteComparison` and validates generated citations. The synthesis, profile revision and rating quality reassessment request commit atomically. A failure preserves the last good revision. |

The native migrations share execution admission, one durable observation per physical attempt, safe provider metadata, disabled content capture and independent technical persistence. Workload rules vary with the outcome and evidence.

| Workload | Admission and provider contract | Acceptance and accounting |
| --- | --- | --- |
| Registry attribution | System-owned native judgment with the TypeSafe byte, elapsed and cost limits. Validates the raw answer contract and verifies the returned Jev model before pricing. | Persists completed and failed proposals for review. Film accepts an eligible result in a separate transaction. |
| Ratings scoring | Viewer-owned journal and profile judgments share one TypeSafe allocation and operation UUID. Reused answers can avoid new calls. | The assessment and scores commit atomically. Only new calls count toward the allocation, and older evidence keeps its original provenance. |
| Profile synthesis | One viewer-owned Responses call when needed. Checks the existing evidence size and strict response contract within bounded transport. Resolved models and provider usage remain observable when returned pricing is unknown. | The synthesis, revision and reassessment commit together. Domain validation and a superseded revision leave technically successful attempts available for diagnosis. |

Ordinary inference uses zero automatic retries. Domain recovery runs from the owning workflow. Verification uses deterministic synthetic transport through each normal entry point, then a separate bounded local and hosted check that verifies delivery, accepted state, correlation, privacy and cleanup. Existing hosted Registry and Ratings checks are recorded in the [maintainer reference](ai_maintainer_reference.md#increment-3a-verification). Profile verification and diagnostic retirement remain [open](ai_maintainer_reference.md#native-profile-synthesis).

Both rating evidence checks return themselves with their interpreted result. `EvidenceJudgmentSession` keeps the shared allocation and captures the operation’s newly sent requests and responses for `AssessRatingQualities`. Quality assessment records accept the named `assessment:` collaborator. Code uses `TasteProfile` for the Glutton Profile and `implicit_assessment` for the saved profile evidence results within a rating quality assessment.

An incremental Glutton Profile assessment can use a `previous_profile_basis`. The saved synthesis `basis` identifies the previous profile revision and the journal changes considered during the refresh.
