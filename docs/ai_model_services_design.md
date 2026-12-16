# AI model services design

AI workflows turn versioned domain evidence into a validated assessment, an immutable evaluation and a durable product result. The owning domain defines the rules for applying that result.

## Service names

Name each AI workflow for the domain outcome it produces. “Glutton Profile” is the viewer-facing name for a personal taste profile.

| Service | Owner | Input and outcome | Status |
| --- | --- | --- | --- |
| **Film quality attribution** | Registry | Assesses film evidence against the quality vocabulary and selection rules to determine which qualities apply to the film. | Initial assignment implemented using existing source context. |
| **Rating quality scoring** | Ratings | Scores a film’s accepted qualities for one viewer’s saved rating, using its journal, the viewer’s published Glutton Profile and the rating fallback. | Implemented. |
| **Taste profile synthesis** | Ratings | Synthesises recurring preferences across the viewer’s film journals into a Glutton Profile revision. | Implemented. |

The **assessment** is the executable AI domain service. Each assessment run executes that service against captured evidence. A **model request** is one provider call within it. An **evaluation** is the retained record of an assessment run. The journal and profile evidence checks belong to rating quality scoring and each has its own question policy. [Assessment terminology and reruns](assessment_reruns.md)

Before implementing or changing an AI pipeline, map its entry point, assessment, provider adapter, evaluation and result models to the roles below in the working task. Compare the mapping with the nearest existing workflow. Record intentional differences in input, evidence, application, failure retention, retry policy and traces. Resolve unclear ownership before writing code.

## Roles

Capture evidence → assess/generate → validate → record evaluation → apply/publish describes conceptual responsibilities, not mandatory classes, interfaces or lifecycle stages. Evidence preparation may remain in a coordinator or a small supporting object; response validation and interpretation normally remain with the executable AI operation. Do not introduce a generic assessment runner or require identical return contracts merely to make workflows look alike. See [responsibility-based naming](architecture_brief.md#service-organisation-and-naming).


| Role | Owns |
| --- | --- |
| Orchestration service | The domain entry point. Loads the subject and current evidence, checks access and eligibility, and coordinates assessment, freshness checks, locking, transactions, recording and application. Names the workflow by its outcome, such as `ScoreRatingQualities`. |
| Assessment/generation operation | Builds the provider-facing input from captured evidence, owns domain questions or synthesis instructions, and produces a completed, validated result. Interprets answers through domain rules. Handles deterministic paths such as baseline scoring or clearing a profile with no notes. Receives a provider collaborator so tests can supply stubbed responses. |
| Configured client | Owns provider authentication and transport, including timeout and retry defaults. Shared adapters can also handle reusable protocol parsing and provider-wide limits. The assessment owns workflow-specific request settings, the expected result shape, and domain failures. |
| Evaluation model | Uses `record!` with the domain subject and `assessment:` named explicitly, such as `record!(rating:, assessment:)`. Saves ordered provider requests in immutable `input` and `assessment.result` in immutable `output`. Validates the evidence and exposes assessed results to the owning aggregate. |
| Aggregate | Owns applicability and the named application action. `Film` applies film qualities, `Rating` applies rating scores, and `TasteProfile` publishes profile revisions. The orchestration service coordinates recording and application in one transaction when required. |
| Result model | Owns the durable product outcome and its invariants. Links to the exact evaluation that produced it. Retains prior results when the domain needs history. Stores the applied values and the source versions needed to use the result. The orchestration service uses those versions to decide when to refresh. Product reads use the result model. |

Reuse the configured client directly when its SDK or shared transport already supports the call. The assessment supplies the workflow-specific request settings, schema and interpretation. The configured client owns authentication, transport, timeout and retry defaults. Add an adapter only for a concrete provider capability the configured client lacks, and record the approved difference from the closest workflow before implementing it.

## Lifecycle and failure handling

The service captures the minimum inputs the assessment needs, including authoritative versions and access scope. Call the provider outside write locks. Before applying the result, acquire the owning lock and re-read the inputs and any current result that could have changed. Reject stale work. When the workflow records completed evaluations only, save the evaluation and its application atomically. When a workflow retains failed or unapplied assessments, keep the evaluation focused on the assessment. The result records what applied. Define how application failures surface and how recovery affects the existing result. Job retries, duplicate delivery, unchanged input, and a provider timeout with uncertain billing need explicit outcomes in the task.

## Evidence and configuration

Keep the structured requests actually sent in `input`, including their phase and non-secret provider settings. Keep received responses and validated decisions in `output`. Deterministic results have no provider requests. Reused evidence retains its source evaluation link. Store source versions so the evidence explains the applied result. The evidence must explain the saved result after the inputs or policy change. Keep scoring values and other product rules in the owning domain's models or model modules. Load non-secret model settings and request limits from configuration files such as `config/typesafe.json` and `config/taste_profile_synthesis.json`. Reuse the lifecycle pattern across domains while each domain retains its own evaluation model and result semantics.

## Prompt versions

Prompt assets follow the Terms of Service convention. Keep numbered files beside their consuming operation, list the versions in `VERSIONS`, and select the active version through `CURRENT_VERSION`. Each prompt family has its own version sequence.

| Prompt family | Versioned assets | Recorded version |
| --- | --- | --- |
| Taste profile synthesis | [v1 instructions](../app/services/ratings/taste_profiling/taste_profile_prompt_v1.txt), [v1 schema](../app/services/ratings/taste_profiling/taste_profile_schema_v1.json), [v2 instructions](../app/services/ratings/taste_profiling/taste_profile_prompt_v2.txt), [v2 schema](../app/services/ratings/taste_profiling/taste_profile_schema_v2.json) | `TasteProfileRevisionEval.output.synthesis.prompt.version` |
| Rating quality scoring · journal evidence check | [v1 policy](../app/services/ratings/quality_scoring/check_journal_evidence_v1.json), [v2 policy](../app/services/ratings/quality_scoring/check_journal_evidence_v2.json) | `RatingQualityEval.output.question_policy.version` |
| Rating quality scoring · profile evidence check | [Question policy](../app/services/ratings/quality_scoring/check_profile_evidence_v1.json) | `RatingQualityEval.output.implicit_assessment.question_policy.version` |
| Film quality attribution · initial assignment | [Question policy](../app/services/registry/quality_management/evaluate_initial_film_qualities_v1.json) | `FilmQualityEval.output.question_policy.version` |
| AI connection check | [Instructions and input](../lib/ai_connection_check_v1.json) | Version on the diagnostic trace and generation |

After public release, create the next numbered asset when changing instructions, templates, criteria or a versioned response schema. Keep released assets intact, register the new version in the owning operation and verify its request and recorded provenance in the same PR. Deploying the code selects the active version. A rollback selects the earlier asset while keeping both versions available.

Saved evaluations keep the version and request that produced them. Historical evaluations retain their original labels or absent version metadata. Reused answers keep their original provenance. The [post-deploy policy check](assessment_reruns.md#assessment-policy-changes) checks the synthesis policy for Glutton Profile assessments and the two evidence policies for rating quality assessments. It compares policy contents. Renaming a policy file or changing its version label alone leaves the saved evidence current.

Glutton Profile [v2 instructions](../app/services/ratings/taste_profiling/taste_profile_prompt_v2.txt) and [v2 schema](../app/services/ratings/taste_profiling/taste_profile_schema_v2.json) require support from at least two films for each conclusion and add a short Home preview after the full narrative and anchored conclusions. The published revision exposes the validated preview from its linked immutable evaluation. Incremental synthesis and quality scoring use the full narrative. A completed assessment with no qualifying pattern publishes an empty narrative and preview with the assessed evidence intact. A new journal entry can then be compared with every current note.

## Tracing and privacy

Define fixed workflow trace names and tags as `TRACE_NAME` and `TRACE_TAGS` on the orchestration service. Use them for the root span and propagate the relevant tags and environment to generation observations. Link spans to the persisted evaluation, and include model and usage on generation spans. Keep credentials, private notes and private model payloads out of trace attributes and exception details. Any payload capture must follow the domain's explicit privacy policy.

## Verification

Use stubbed provider responses to verify input and output boundaries, result linkage, invalid responses, stale inputs, duplicate application, and rollback or failure retention. Use in-memory spans to verify hierarchy, metadata and privacy. Exercise the workflow's actual service entry point and its model application rules. Live provider calls and hosted trace export require their own authorization and verification.

## Reference implementations

- **Rating quality scoring.** [ScoreRatingQualities](../app/services/ratings/quality_scoring/score_rating_qualities.rb) delegates to [EvaluateRatingQualities](../app/services/ratings/quality_scoring/evaluate_rating_qualities.rb), which combines the journal and profile evidence judgments. [RatingQualityEval](../app/models/ratings/rating_quality_eval.rb) records the assessment and [Rating](../app/models/ratings/rating.rb) applies the scores in the same transaction. Duplicate or older candidates leave no new evaluation or scores.
- **Film quality attribution.** [AssignInitialFilmQualities](../app/services/registry/quality_management/assign_initial_film_qualities.rb) delegates to [EvaluateInitialFilmQualities](../app/services/registry/quality_management/evaluate_initial_film_qualities.rb). [FilmQualityEval](../app/models/registry/film_quality_eval.rb) retains failed assessments. Film applies the completed assessment to create authoritative [FilmQuality](../app/models/registry/film_quality.rb) associations.
- **Taste profile synthesis.** [RefreshTasteProfile](../app/services/ratings/taste_profiling/refresh_taste_profile.rb) delegates to [GenerateTasteProfile](../app/services/ratings/taste_profiling/generate_taste_profile.rb), which calls the OpenAI client configured by the [AI initializer](../config/initializers/ai.rb). [TasteProfileRevisionEval](../app/models/ratings/taste_profile_revision_eval.rb) records the completed assessment. The [TasteProfile](../app/models/ratings/taste_profile.rb) parent publishes the revision. Each immutable [TasteProfileRevision](../app/models/ratings/taste_profile_revision.rb) owns the applied profile text and retains its evaluation link. The refresh service compares saved notes per film.

The three implemented workflows have distinct persistence rules.

| Capability | Composition and persistence |
| --- | --- |
| Film quality attribution | AssignInitialFilmQualities captures stored source/vocabulary; EvaluateInitialFilmQualities executes judgments and deterministic selection. FilmQualityEval commits before the separately locked Film application, retaining failed or unapplied assessment evidence. |
| Rating quality scoring | `ScoreRatingQualities` captures current and reusable evidence. `EvaluateRatingQualities` combines the journal evidence check (`CheckJournalEvidence`) and the profile evidence check (`CheckProfileEvidence`). The evaluation and the complete score set commit atomically. Failed or obsolete work leaves the last applied set intact. |
| Taste profile synthesis | `ProcessProfileRefreshes` handles requests. `RefreshTasteProfile` captures and rechecks evidence. `GenerateTasteProfile` uses `NoteComparison` and validates generated citations. The evaluation, profile revision and rating quality reassessment request commit atomically. A failure preserves the last good revision. |

Both rating evidence checks return themselves with `result` and `provider_calls` readers so `EvaluateRatingQualities` can capture evidence consistently. Evaluation records accept the named `assessment:` collaborator. Code uses `TasteProfile` for the Glutton Profile and `implicit_assessment` for the saved profile evidence results within a rating quality evaluation.

An incremental Glutton Profile assessment can use a `previous_profile_basis`. The saved synthesis `basis` identifies the previous profile revision and the journal changes considered during the refresh.
