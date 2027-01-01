# How Glutton uses AI today

Maintainer reference for the running Registry, Ratings and Foundation AI workflows.

Update this guide when each implementation increment is complete. The [AI standardisation plan](ai_architecture_standardisation.md) and [Film Analysis proposal](film_analysis_proposal.md) describe agreed future work. The [reference index](ai_and_film_analysis_references.md) identifies the authority for each document.

Glutton uses AI to judge whether sources support film qualities, interpret what a viewer's private journal or Glutton Profile says about a quality, and synthesize recurring preferences into a profile. Rails decides which qualities to accept, how to calculate scores, when to publish a profile, and what Recommendations shows. A model response supplies evidence or a proposal. The owning domain validates it and applies changes.

Linked code and tests describe the implemented contracts. See [Increment 3A verification](#increment-3a-verification) for live model checks and the [Registry cutover](operations/registry_attribution_cutover.md#production-outcome) for production migration and reader checks.

Registry 4B and [Ratings 4C](operations/ratings_scoring_cutover.md#production-outcome) are deployed. The 4D names and Profile lifecycle below describe this branch. Use the deployed code until the [coordinated release](operations/profile_cutover.md). [Specification](ai_artefact_implementation_plan.md) · [Cutover design](ai_artefact_cutover_design.md)

## 1. What runs and why

| Capability | Why and when it runs | Information supplied and model result | What Glutton decides |
| --- | --- | --- | --- |
| Initial film quality attribution | Produce catalogue qualities when a film is imported with usable Wikipedia context. Also available through the controlled load and explicit initial-assignment retry paths | Jev sees the film title, numbered source paragraphs, and a typed question with each quality's definition and exclusion. It returns support probabilities and usage | Registry selects qualities at or above 0.60 within individual category ceilings, rechecks source and vocabulary, and writes accepted film–quality links |
| Rating quality assessment and scoring | Interpret what a viewer values when they submit or revise a rating, and reassess when their published profile or an authorised reconciliation selects their ratings | Jev receives the rating reaction, accepted quality definitions and private journal when present. It can also judge unresolved qualities against the latest private Glutton Profile. It returns typed probabilities | Ratings interprets judgments and calculates an integer score and source for each captured quality. It atomically persists and applies the complete score set |
| Glutton Profile synthesis | Turn recurring patterns across private journals into an explainable profile. Scheduled evidence dispatch, authorised policy reconciliation and superuser self-refresh queue the same individual job | OpenAI receives film context tied to the notes and, for an incremental refresh, prior claims and surviving evidence with journal changes. It returns a narrative, conclusions with citations, and a short preview | Ratings verifies citations and source freshness, publishes an immutable revision, and requests score reassessment. It can skip a call or publish a cleared revision under deterministic rules |

Recommendations ranks and displays matches by arithmetic over existing scores. It does not make a model call when opening a recommendation, dashboard or film page. TMDB, Wikidata and Wikipedia provide source data through ordinary clients. TypeSafe/Jev and OpenAI are the model integrations in the current application paths. [Current implementation plan](implementation_plan.md) · [Registry admin review](film_quality_requirements.md#admin-review-and-source-maintenance) · [Match calculation](../app/services/recommendations/candidate_selection/calculate_recommendation_match.rb)

## 2. Three workflows you can explain end to end

### A film arrives in the catalogue

**Illustrative example.** A viewer imports *The Last Lantern*. The source paragraph describes a lighthouse keeper unable to leave an enclosed tower during a storm. A second paragraph says nothing about a creature. Assume Jev returns 0.86 for confinement, 0.72 for isolation and 0.18 for creature threat. Also assume both supported qualities fit their category ceilings.

1. `ImportDiscoveredFilm` saves the source context supplied by Registry and queues `AssignInitialFilmQualitiesJob` with one `film_id:` when the film is ready. The assignment command checks that the film has usable sources and no current set. It snapshots the source and the version of the vocabulary it will assess.
2. `CaptureQualityVocabulary` projects ordered definitions and categories for assignment and again under acceptance locks. `ObtainFilmQualityJudgment` resolves a compatible complete batch or asks the native `FilmQualityJudge` one Noul per quality in one request. The judgment stores verified probabilities, request evidence, policy and original usage. No paragraph citations are collected.
3. `AssessInitialFilmQualities` resolves a selection for this judgment and the captured source and vocabulary. Here confinement and isolation meet the threshold and ceilings. `AcceptInitialFilmQualities` rechecks source, vocabulary, policies and authority under locks. Film accepts both links and moves the current pointer in one transaction.
4. If selection fails, an eligible retry resolves the saved judgment. If acceptance fails, it can reuse both records. Two concurrent calls can dispatch before either commits, or a successful request can be lost before insertion. Neither case guarantees a single billable dispatch. A zero-match assessment stays unapplied and reusable. A current set blocks a new assignment. [Compatibility and ownership](film_quality_requirements.md#film-quality-assessment-evidence)

[Import trigger](../app/services/registry/catalogue_maintenance/import_discovered_film.rb) · [Assignment](../app/services/registry/quality_management/assign_initial_film_qualities.rb) · [Film application](../app/models/registry/film.rb) · [Tests for zero matches and stale inputs](../test/services/registry/quality_management/assign_initial_film_qualities_test.rb)

### A viewer rates that film

**Illustrative example.** Riley rates *The Last Lantern* **Brilliant**, with a journal saying, “Being trapped in the tower is exactly what made this work for me.” Assume Jev yields an unambiguous journal judgment that confinement reinforces the viewer's positive reaction. Assume the published profile supports isolation, and a third assigned quality, slow pacing, has no available preference evidence.

1. Ratings saves the rating and enqueues `ScoreRatingQualitiesJob`. An initial submission also publishes `RatingSubmitted` for downstream Library and Recommendations behavior. That event reports the submitted rating and precedes application of scores. Edits create a new rating record and enqueue assessment again. Changed journal text also marks profile synthesis pending.
2. `ScoreRatingQualities` loads the current rating, relevant quality definitions and current profile revision. `AssessRatingQualities` combines the evidence checks. `ObtainJournalJudgment` sends typed questions about preference and execution. For qualities without a decisive journal judgment, `ObtainProfileJudgments` can ask additional questions about the published profile. Unchanged compatible judgments can be reused with recorded provenance. Where neither notes nor usable profile evidence requires judgment, deterministic baseline scoring may need no model call at all.
3. Each check requires the exact question scope configured by its Judge and commits a validated batch. `RatingQualityAssessment` validates decisions and origins. Rails interprets probabilities using configured thresholds and conflict rules. Assuming the example judgments pass, Rails writes confinement **+5** from the rating journal, isolation **+3** from the Glutton Profile, and slow pacing **+2** from the overall Brilliant rating. Jev never returns those point values. Direct judgments can also produce a negative score or zero depending on the evidence and reaction.
4. `RatingQualityAssessment#resolved_evidence_for` gives Rating the source and determination for each quality. Only the numeric calculation belongs to `RatingQualityScores`. `AcceptRatingQualityScores` rechecks ownership, inputs, policies and authority. `Rating#accept_quality_set!` publishes a whole set and pointer atomically. Earlier judgments and interpretations survive a failed application. Current reads omit the previous submission even while its replacement is unscored. Recommendations independently computes matches from current contributions.

[Submit and enqueue](../app/services/ratings/rating_recording/submit_rating.rb) · [Assessment orchestration](../app/services/ratings/quality_scoring/score_rating_qualities.rb) · [Judgment interpreter](../app/services/ratings/quality_scoring/score_rating_qualities/interpret_quality_evidence.rb) · [Fixed scoring rules](../app/models/ratings/rating_quality_scores.rb) · [Scoring tests](../test/services/ratings/quality_scoring/score_rating_qualities_test.rb)

### A journal change refreshes the Glutton Profile

**Illustrative example.** Riley's notes now include “Being trapped in the tower is exactly what made this work for me” about *The Last Lantern* and “The locked pumping station made the tension build” about *Water Below*. Assume OpenAI proposes that Riley often likes tension that builds in confined places, with an exact excerpt from each note, plus a short Home preview.

1. The changed journals upsert a pending `TasteProfileRefreshRequest` generation. Every 15 minutes the production dispatcher queues individual refresh jobs for pending journals. Authorised policy reconciliation queues jobs immediately for stale profiles and pending evidence. An active superuser can queue a refresh of their own profile. GoodJob serializes all three paths per viewer. Only journal changes create evidence requests. All triggers use the same refresh. When evidence suffices, inference resolves the full inputs including the film context even when journal texts match. Publication preserves equivalent revisions and citations.
2. `RefreshTasteProfile` captures current journals through `JournalEvidence`. `ObtainTasteProfileInference` checks the owner’s history for a complete match, then considers same-policy incremental coverage, including unpublished inference. Missing or superseded provenance requires all eligible journals without prior claims. Validate narrative, preview, empty-result consistency, ordered anchors, eligible unique quotes and two-film support before committing inference.
3. `BuildTasteProfileSynthesis` formats text, maps equivalent journal IDs and derives offsets in memory. On retry or a processing-only change reuse compatible inference. Below the active minimum (two films in v2), clear deterministically. Identify clearing by a processing version without an inference, never by applying today’s minimum to history. A generated no-pattern result keeps its inference.
4. `PublishTasteProfile` checks live evidence and accepted coverage under the active owner lock. A parent alone supplies no publication. Only a new accepted revision commits `RatingQualityScoringRequest` and `ScoreRatingQualitiesForUserJob`. Home, Profile and Ratings follow the latest published revision. [Side-by-side reference](ai_artefact_cutover_design.md#workload-comparison-for-4d)

[Refresh coordinator](../app/services/ratings/taste_profiling/refresh_taste_profile.rb) · [Processing](../app/services/ratings/taste_profiling/refresh_taste_profile/build_taste_profile_synthesis.rb) · [Publication](../app/models/ratings/taste_profile.rb) · [Scheduler](../config/initializers/good_job.rb) · [Response and revision tests](../test/services/ratings/taste_profiling/refresh_taste_profile_test.rb)

## 3. Who does what

- **OpenAI** runs generative inference for profile synthesis. RubyLLM renders and sends the Responses request. The inference operation enforces the full specialist contract, including citations, before persistence. [OpenAI Responses API](https://developers.openai.com/api/reference/resources/responses/methods/create) · [Provider configuration in Glutton](ai_configuration.md)
- **Jev** is the judgment model used for typed questions about supplied state. A Noul answer expresses the model's estimated probability for a proposition. It does not supply an accepted association, a numeric preference score or a profile. **TypeSafe** is the provider/API serving Jev. Registry and Ratings use the native TypeSafe provider and validate judgment integrity before interpreting answers. [TypeSafe's explanation of state and questions](https://docs.typesafe.ai/introduction/quickstart.md) · [System One compatibility](rubyllm_typesafe_compatibility.md)
- **ProviderRequest** handles bounded HTTPS and JSON for Registry source clients. It has no knowledge of Jev questions or acceptance rules. Native model workloads use RubyLLM transport with narrowly scoped provider checks. [Shared HTTP implementation](../app/services/provider_request.rb)
- **Registry and Ratings** prepare domain evidence, own prompts and typed questions, interpret results, persist judgments, assessments and Profile inference, and accept changes under their domain models. Active Job and GoodJob provide background execution and concurrency mechanisms. Domain code handles staleness, duplicate work, acceptance and recovery. [AI roles](ai_model_services_design.md) · [Job configuration](../config/initializers/good_job.rb)
- **Honeycomb** receives metadata-only native inference and ActivityMonitoring business spans through shared OpenTelemetry. Accepted film associations, scores and profiles remain in their domain records. [Telemetry setup](ai_configuration.md) · [Trace implementation](../lib/activity_monitoring.rb)

## 4. Configuration reference

| Setting | Where defined | How it resolves and who consumes it |
| --- | --- | --- |
| Provider and endpoint | Native specialist declarations | Registry and Ratings use TypeSafe System One. Profile uses OpenAI Responses. RubyLLM owns the endpoints, authentication and HTTP behavior. |
| Model and task policy | Native specialists and adjacent assets | Registry selects Jev 1.14.0 and its v1 attribution policy. Ratings uses the same exact model for journal v2 and profile v1. The Profile Agent selects GPT-6.1 Terra, v2 instructions and a strict schema, low reasoning, disabled truncation, no provider-side storage and a 3,200-token output cap. |
| Credentials | Rails boot environment and explicit verification contexts | `OPENAI_API_KEY` and `TYPESAFE_API_KEY` configure RubyLLM globally. A supplied context is authoritative, even when its key is missing. Use explicit isolated keys and contexts for verification. |
| Workload bounds | Executing services and Registry batch command | One attribution judgment, up to two Ratings judgments per scoring invocation, and one Profile generation. The domain checks evidence size and the Profile Agent caps output. Registry batches require a positive film limit. RubyLLM uses native phase timeouts with zero automatic retries. |
| Usage and pricing | Native result objects and the Rails RubyLLM initializer | Estimate Jev cost with a single exact-model price override of USD 0.042 per million input tokens. The catalogue supplies known OpenAI estimates. Profile costs remain unknown if the returned model cannot be resolved. |
| Observability | RubyLLM and ActivityMonitoring | Native Agent, chat and judgment spans supply model and usage metadata. ActivityMonitoring reports and correlates business operations. The shared exporter filters content and provider-specific values. |

Server environment values are applied at boot. Development uses the normal Dotenv Rails precedence. Explicit verification credentials have separate variable names and must be supplied deliberately. Configuration changes take effect when the process loads the deployed code. [RubyLLM initializer](../config/initializers/ruby_llm.rb)

### Changing configuration safely

- **Change a model.** For Glutton Profile synthesis, edit the native model declaration in `TasteProfileSpecialist` and verify that the model supports the Responses options, strict schema, reasoning and latency/storage settings the assessment expects. For Jev, the Registry and Ratings judges declare the exact model and provider. Verify model echo, typed answers, pricing and judgment behaviour for the affected workload.
- **Change a workload limit.** Edit evidence limits in the executing operation in `ObtainTasteProfileInference`, `ObtainFilmQualityJudgment` or the scoring checks and `EvidenceJudgmentRequests`. Change the profile output-token cap in the native specialist. Check actual admission and saved configuration with synthetic transport before approved live verification.
- **Change a prompt.** Add a new numbered version for every effective policy change and keep released versions immutable. Update the specialist’s active `VERSION` and test the effective request, captured policy and downstream acceptance. Restore earlier behaviour by publishing a new version. Ratings scoring uses independent policy versions. Profile processing has its own version. Effective content remains relevant for historical admission. [Forward-only policy versions](ai_architecture_standardisation.md#forward-only-ai-policy-versions) Use the independent Ratings tasks to admit work for saved scores or published profiles and check completion through GoodJob and the domain records. [Commands and recovery](assessment_reruns.md#assessment-policy-changes) Existing film associations cannot be replaced by rerunning the initial assignment command.
- **Introduce another provider.** Today this is an implementation change. Define the missing provider-specific capability, credentials, response and failure contract. Prefer the configured client directly when it already supports the operation. Keep prompts, validation, acceptance and persistence in the owning domain; add transport only when a capability requires it and preserve the test and telemetry boundaries. Endpoint overrides and model pins should not be treated as a provider migration.
- **Check historical configuration.** For a linked film assessment follow `film_quality_judgment` to its `input`, model, probabilities and provenance. Observed baselines have no inference provenance. For a rating assessment, follow `journal_judgment` and `profile_origins` to each original batch, its model, input, policy and usage. Check composition on the assessment and scoring on the set. Observed Profile revisions have no processing link. For a new publication, inspect the revision’s processing version and, for new generated results, the linked inference’s evidence, model, version and provenance. Older records can lack new fields. Deterministic outcomes and work that reused evidence can have no effective new model call. Historical secret values and some SDK defaults are intentionally absent. Use the deployed commit and dependency lock to recover omitted defaults when needed.

[Versioning and test conventions](ai_model_services_design.md) · [Policy reruns](assessment_reruns.md)

## 5. Data and execution flow

Capture source and private evidence at the owning domain boundary. Call the configured provider outside the application transaction. Before applying, reacquire the applicable lock and recheck the source snapshot, effective policy and accepted result. Registry commits judgment, selection and acceptance independently, Ratings commits judgments, interpretation and score acceptance independently, and Profile commits inference and processing separately before atomic publication with its scoring obligation. The [AI model services design](ai_model_services_design.md#lifecycle-and-failure-handling) explains the intentional differences.

### Storage and compatibility

Registry stores inference provenance on `film_quality_judgments` and selection results on `film_quality_assessments`. The named `score-rating-qualities` span correlates journal and Profile calls under a shared operation UUID. The scoring operation records `rating_quality_assessment.id` and `rating_quality_set.id` and reports the outcome to the enclosing operation. Compare the returned set to the expected head to distinguish `scored` from `already_scored`. Losing freshness is `superseded`. Technical faults retain their error type. Follow `ratings.current_rating_quality_set_id` to the set and its members. Generated sets link to an assessment. New generated Profile revisions link to their inference. All revisions store their narrative, nullable summary, annotations and original journal references. Read the cited rating version under the owner, even after resubmission. The [catalogue extractor](../script/film_knowledge/README.md) must match the deployed schema and preserves the SQLite output contract. The [Registry cutover](operations/registry_attribution_cutover.md) retired legacy assessments after verifying observed memberships.

For Registry, start with `film.current_film_quality_set` and follow its optional `film_quality_assessment`. Observed sets preserve exact membership without a processing origin. For newly generated work, the assessment links to `FilmQualityJudgment`. Its `provenance` holds the original business operation UUID, trace ID when available, token counts, estimated cost and source attribution. Reuse adds no native invocation. The later business operation can refer to an existing assessment ID. Failed inference leaves no new artefacts. A failure during selection leaves the committed film-owned judgment. Use the [workflow and storage diagrams](ai_artefact_cutover_design.md#registry-film-quality-attribution) to trace the three commits.

For diagnosis, follow the accepted association, score or revision to its owning proposal. Use its business operation UUID and recorded correlation reference to find the corresponding ActivityMonitoring operation, then inspect the native child spans in Honeycomb. For failures without a proposal, follow job delivery to the business operation. Older work may have a matching historical Foundation execution and attempt rows. Use metadata and aggregate usage in read-only investigations and keep private input and output out of exports.

## 6. Operations and troubleshooting

| Start with | What to check | What the records can establish |
| --- | --- | --- |
| Import completed but a film has no qualities | Confirm usable source context, absence of a current set, and that the `registry_assignment` queue is processed. Inspect the individual GoodJob outcome and operation trace. Zero matches log a warning. Inspect film-owned judgments, assessments and the current set | A completed zero-match assessment explains the absence of assignments and remains unapplied. A completed assessment without links can be stale, rejected at application or legitimately empty; inspect selection and operational outcome before retrying |
| Rating has no new scores | Check the job, active owner, latest rating, current Registry membership and relevant publication. Inspect the current pointer, then independent judgments and interpretations. | No qualities, full reuse, supersession and failure differ. A persisted assessment need never have been accepted. Observed scores have no processing links. |
| Profile preview is stale or empty | Check the pending `TasteProfileRefreshRequest` generation and job state, then latest `TasteProfileRevision` and any linked inference. Check the worker's sanitized profile failure count by reason and trace. Inspect whether there was enough distinct evidence or a valid no-pattern/cleared result | A published empty revision can be valid. A failed attempt can preserve the previous publication and pending request. The profile preview and full text remain tied to the same published revision |
| Provider failure or invalid structured response | Follow the job and operation, then inspect the native judgment or chat span. Separate model/transport failures, invalid response contracts and rejected domain evidence | A failed Registry assessment may retain a reason. Ratings preserves the last valid scores or profile and existing pending-work recovery. |
| Usage and cost | Read a completed proposal’s reported usage and approximate cost, or inspect native model usage metadata in Honeycomb | A missing estimate represents unknown cost. Technical history may be missing after interruption. Use provider-side reporting for billed totals. |

### Commands and tests

From a configured **development or test checkout**, the following existing commands inspect task availability or run ordinary stubbed test files. The suite commands write to the isolated test database as normal tests do. They were provided for future use and were not executed in this assessment.

```sh
bin/rails test test/lib/ai_configuration_test.rb test/services/provider_request_test.rb test/lib/foundation/ai/system_one_response_test.rb
bin/rails test test/services/registry/quality_management/assign_initial_film_qualities_test.rb test/jobs/registry/assign_initial_film_qualities_job_test.rb
bin/rails test test/services/ratings/quality_scoring/score_rating_qualities_test.rb test/jobs/ratings/score_rating_qualities_for_user_job_test.rb
bin/rails test test/services/ratings/taste_profiling/refresh_taste_profile_test.rb test/jobs/ratings/refresh_taste_profile_job_test.rb test/integration/activity_monitoring_test.rb
```

- For read-only configuration checks, inspect the native initializer and specialist declaration. Confirm the expected credential names are present without printing their values. Use synthetic transport to verify the effective provider request without sending inference.
- The repository's `test/live/` files, documented operator assignment commands, and manual profile refresh can call providers. They are outside the stubbed suite above. The Registry no-qualities Admin view and assessment evidence can be used to inspect the current catalogue where authorized. A retry or manual refresh belongs to the owning workflow after determining why the prior attempt failed.
- For database investigation, use a read-only connection and select record IDs, relationship keys, status, reason, model, trace ID, aggregate usage or timestamps where applicable. Avoid selecting whole `input` or `output` objects into logs. Those records can contain source snapshots and private journal text.

[AI configuration](ai_configuration.md) · [Development workflow and opt-in live checks](development.md) · [Operational reruns](assessment_reruns.md)

## 7. Legacy and proposed workflows

The former OpenAI catalogue generator, remote prompt-fetch workflow and draft publication path are retired. Later re-attribution of an accepted quality set and editor approval remain [Registry work](film_quality_requirements.md#admin-review-and-source-maintenance). The final Slice 4A design specifies explicit capability orchestration, independently stored judgments and assessments, and distinct acceptance and publication operations. The viewer-owned `TasteProfile` owns `TasteProfileInference` and published `TasteProfileRevision` records. A compatible journal resubmission can keep the accepted revision and its original citations. Domain requests remain distinct from GoodJob execution attempts. Ratings 4C is deployed. Profile 4D awaits release approval. [Service and storage contracts](ai_artefact_cutover_design.md) · [Reconciliation](assessment_reruns.md#artefact-reconciliation)

The separate [Film Analysis plan](film_analysis_proposal.md) owns its future workflow. [Recommendations](recommendations_design.md#current-match-and-admission) ranks current applied scores without invoking a model.

## Foundation AI

The three workloads use native global RubyLLM configuration. Foundation applies shared privacy settings and registers one Jev price. It retains a small System One validator because the native typed result can discard unexpected answers or accept invalid probability values. Glutton installs zero RubyLLM prepends or custom production adapters. [TypeSafe compatibility](rubyllm_typesafe_compatibility.md)

### Running a specialist

Profile uses `TasteProfileSpecialist.chat(request_context: context)` with a declared runtime input and deferred `context` block. Pass nil for the global configuration. Keep `ask_later(evidence).generate` for a single native generation without tool execution. Use `Specialist.judge(state, questions: questions, context: context)` for a one-shot judgment. Each specialist declares its model and owns its released policy. Business services construct evidence and interpret validated results. Verification should exercise the actual adapter and Authorization routing with dummy credentials.

### Persistence and recovery

Domain proposals hold policy, relevant request and response evidence and observed usage. Where available they record native estimated cost for newly completed calls. Neither the native usage ledger nor native transcripts are enabled in the database. The legacy `ai_executions`, `ai_execution_attempts` and `ai_execution_contents` tables remain available for historical diagnosis with their existing account cascades and private-content ownership. Current inference does not write those rows. Retirement or purge requires a separate reviewed storage decision.

Native agent events wrap the Agent run, chat events cover model rounds or fallback candidates, request events wrap transport and retries, and usage events are emitted after a physical attempt finishes. Workers can be interrupted without a completed observation. Glutton accepts that limitation. GoodJob and domain transactions retain their current idempotency, stale checks, rollback and pending-work recovery.

### RubyLLM upgrade gate

Recheck native context precedence, provider wire rendering, typed response validation, price availability, event hierarchy and content capture. Exercise both judges, Profile and the focused observability and domain lifecycle tests. Review whether each local result check remains necessary in the new version. [Pinned lifecycle events](https://github.com/crmne/ruby_llm/blob/v2.2.3/docs/_reference/instrumentation-events.md)

### Native tracing and exporters

ActivityMonitoring reports the business operation and persists its correlation reference on domain proposals. RubyLLM creates nested inference spans on the same trace. The shared exporter filters exception events and messages, result-model and finish details, and some provider or tool identifiers. Content capture and body logging are off. Native usage metadata supports operational diagnosis. Cost estimates are available from completed domain work, while billed totals remain with the provider.

### Native profile synthesis

`TasteProfileSpecialist` declares released v2 instructions and schema alongside its model and options. RubyLLM sends its native Responses input array, non-streaming flag and encrypted-reasoning field request with `store: false`. The private inference record holds the complete result after schema and domain checks. The native v2 contract remains unchanged. Observed business history cannot supply incremental inference context.

The specialist checks explicit completion, non-refusal text, allowed output items and the declared JSON shape before Ratings accepts any evidence. The inference records the requested model, actual model, effort, output cap and available accounting. Test the native envelope at the transport boundary. RubyLLM handles provider parsing and redaction. The workload translates native provider errors and validates returned results before acceptance. Unexpected native exceptions follow the existing job failure and recovery path. Native usage can be present for a reply subsequently rejected by Glutton. Technical validation errors mark the business operation as failed. A valid structure with invalid citations is a domain rejection. Both preserve the last valid profile and leave the worker’s existing pending-work rules in place.

#### Increment 3C local live verification

The local harness passed 26 assertions on implementation commit `85ba3f63`. A read-only lookup confirmed access to `gpt-6.1-terra` with the maintainer-approved Glutton development project key. Two OpenAI Responses inference requests completed with zero retries. Initial synthesis published valid citations. Unchanged evidence kept the same revision without inference. Incremental synthesis published remapped citations while preserving the original citations. Both clearing steps ran without inference.

| Stage | Revision / synthesis | Input tokens | Output tokens | Native estimate in USD |
| --- | --- | ---: | ---: | ---: |
| Initial | 1 / 1 | 1,241 | 206 | 0.0025805 |
| Incremental | 2 / 2 | 1,413 | 235 | 0.0015989 |

Both calls requested and returned `gpt-6.1-terra`. The estimates were recomputed from recorded token usage and RubyLLM’s pinned price catalogue. Provider billing was outside the check. Each native chat trace correlated with its business publication. No legacy execution, attempt or content rows were written. The local log and trace inspection found no sampled journal text, prompt fragment or credential. SQL logs showed filtered synthesis and profile fields. The isolated database was empty of verification records after cleanup and was dropped.

The first observer missed the detailed snapshots because it misread the native Responses input array. A corrected observer passed a synthetic rehearsal, then a separately approved rerun on the same implementation passed all 26 harness assertions with two more requests and zero retries. The two persisted requests matched the released v2 instructions and schema, `store: false`, low reasoning effort and the 3,200-token output cap. Provider responses matched the saved proposals. The incremental request included the previous profile and current evidence changes. The original revision and synthesis remained unchanged.

| Rerun stage | Revision / synthesis | Input tokens | Output tokens | Saved estimate in USD |
| --- | --- | ---: | ---: | ---: |
| Initial | 17 / 17 | 1,241 | 178 | 0.0010989 |
| Incremental | 18 / 18 | 1,405 | 247 | 0.0016489 |

Both rerun calls requested and returned `gpt-6.1-terra`. The provider reported token usage and RubyLLM supplied the saved estimates. Local native and business spans matched the persisted operation and revision links. The observer compared live-generated text, synthetic evidence, instructions, provider output and the credential against local logs and in-memory spans. It found no sampled private values or trace content attributes. No traces were exported. All verification rows and test jobs were removed, and the dedicated database was dropped.

The local gate is complete. [Local procedure](development.md#profile-synthesis-live-verification) · [Verification record](https://github.com/adambelton/glutton/pull/222)

#### Increment 3C hosted verification

Production deployed squash merge `32ea3389083810d2deba969e7dee264e3ac299b7` on 20 December 2026. Its tree matched the approved draft head `705ed81b`, whose changes after reviewed implementation `85ba3f63` were confined to this reference. Main Repository checks passed before the normal Render release. Web completed `db:prepare` and went live at 21:04:08 UTC. The replacement worker went live at 21:03:09 UTC and completed an ordinary job after the outgoing GoodJob scheduler shut down. Both Rails runtimes reported the merge SHA and passed a database read. Web returned HTTP 200 on `/up` and the catalogue-backed landing page. Honeycomb received request and job spans on the merge SHA. [Main CI](https://github.com/adambelton/glutton/actions/runs/50678412084) · [Deployed revision telemetry](https://ui.eu1.honeycomb.io/glutton/environments/production/datasets/glutton-production/result/ze-AXRQfNfMF)

The reviewed provider preflight uses OpenAI project access and the intended restricted service key's Responses Write permission. The key lacks catalogue read permission, which accounts for the model lookup rejection. TypeSafe authenticated and documented direct use of `jev-1.14.0` despite returning aliases from its catalogue. The first normal Registry and Profile calls confirmed actual production access. The owner accepted that GoodJob may re-enter an interrupted job after provider dispatch and before durable publication. This risk does not change the planned five requests. The verification used the synchronous Registry operator path and regular Ratings and Profile GoodJob paths. No worker interruption, background replay or RubyLLM retry was observed. [OpenAI permission model](https://developers.openai.com/api/docs/guides/rbac) · [TypeSafe model catalogue](https://docs.typesafe.ai/models.md#listing-models)

| Workload | Requested and returned model | Input | Output | Estimated USD | Persistence evidence |
| --- | --- | ---: | ---: | ---: | --- |
| Registry attribution | `jev-1.14.0` | 19,391 | 4,596 | 0.000814422, reconstructed | Assessment 4836, film 4837 |
| Ratings journal v2 | `jev-1.14.0` | 2,180 | 432 | 0.00009156 | Assessment 4736, rating 2001 |
| Ratings profile v1 | `jev-1.14.0` | 1,440 | 202 | 0.00006048 | Assessment 4736, rating 2001 |
| Profile initial v2 | `gpt-6.1-terra` | 1,257 | 193 | 0.0025355 | Revision and synthesis 38 |
| Profile incremental v2 | `gpt-6.1-terra` | 1,435 | 264 | 0.0017714 | Revision and synthesis 39 |

Five native inference spans were observed. The total estimate was USD 0.005273362. Four estimates came from saved native results. Registry's estimate was reconstructed using trace input tokens and the configured exact-model rate. Provider billing was outside the check.

- **Registry.** One native judgment correlated with the Registry operation and persisted assessment ID. The operation span reported no error. The verification runner then used a nonexistent timestamp column in its legacy-row query and failed to print the saved assessment summary. Cleanup removed the film and assessment before a fresh inspection of the effective questions, selected association set, threshold decisions and native cost. Those checks remain unverified for this production record. The request was not repeated. [Registry trace](https://ui.eu1.honeycomb.io/glutton/environments/production/trace/5G-Wu8fPAmfD)
- **Ratings.** One worker execution applied two baseline scores of 2 and a profile-derived Sustained dread score of 3. The persisted assessment matched the released policies and recorded one journal and one profile judgment under the same operation. An operator-side polling query cached stale status. A fresh database session confirmed the completed job and saved result before the polling process was interrupted for cleanup. The actual worker job was never interrupted. [Ratings trace](https://ui.eu1.honeycomb.io/glutton/environments/production/trace/dL-1tSoWsiAx)
- **Profile.** Initial and incremental native Responses requests matched released v2 instructions and strict schema, array input, `store: false`, low reasoning effort and the 3,200-token cap. Both outputs passed technical and domain checks. Unchanged evidence kept revision 38 without a model call. Incremental synthesis used revision 38 and the evidence changes, cited current ratings 2004 and 2005 and preserved the original revision and synthesis. Removing supporting notes published empty revision 40 without a model call. The three publications each enqueued and completed normal Ratings reassessment. Dedicated films without accepted qualities kept those jobs inference-free. The fixture harness used direct domain methods to stage journals and scoped work requests. It exercised the Profile publication work requests, with no synthetic rating-submission event streams. [Initial trace](https://ui.eu1.honeycomb.io/glutton/environments/production/trace/CG-mE2i89CvC) · [Unchanged trace](https://ui.eu1.honeycomb.io/glutton/environments/production/trace/cS-RtzGVYsfF) · [Incremental trace](https://ui.eu1.honeycomb.io/glutton/environments/production/trace/zD-cNBY1Pf28) · [Clearing trace](https://ui.eu1.honeycomb.io/glutton/environments/production/trace/aU-L7xxCxCA6)

The reviewed configuration disables content capture and provider body logging, with zero automatic RubyLLM retries. Each of the five inspected native spans contained model and usage metadata, zero events and no prompt or response content attributes. Across 82 Render application log entries in the verification window and the inspected trace fields, searches found no sampled synthetic journal, seeded profile, Registry source or prompt fragments and no credential-shaped values. Known synthetic job IDs in the worker log and model fields in the traces supplied positive controls. The inspection did not compare exact live-generated text or actual credential values.

An independent database check after cleanup found no verification guests, films, quality links, assessments, ratings, profiles, revisions, syntheses, refresh or reassessment requests, event streams, jobs or executions. It also found zero new legacy Foundation executions, attempts or associated contents in the verification window. Production `/up` returned HTTP 200 after cleanup, and the replacement worker continued to complete ordinary jobs. Unrelated production jobs remained enabled.

Hosted verification established both providers' live access and the three production execution paths. The maintainer accepted the hosted verification results, including the Registry persistence evidence gap and privacy sampling limits. No additional paid inference is required for the verification gate. The subsequent retirement removes the connectivity command, fixed test prompt, direct OpenAI SDK and isolated Langfuse exporter. Historical Foundation execution, attempt and content records remain available and retain their account deletion behavior. [External configuration audit](operations/third_party_services.md#retired-langfuse-integration)

#### Production retirement and migration closeout

The RubyLLM migration is complete through Increments 3A, 3B and 3C. Production Registry attribution, Ratings scoring and Glutton Profile synthesis use native RubyLLM. Honeycomb receives metadata-only telemetry over the shared OpenTelemetry pipeline. ActivityMonitoring records and correlates business operations, and the domains own proposal provenance and acceptance. The accepted local and hosted verification above records the Registry persistence reporting gap and privacy sampling limits. The retirement required no additional paid inference.

[PR #224](https://github.com/adambelton/glutton/pull/224) retired the connectivity diagnostic, direct OpenAI SDK and active Langfuse code. Reviewed implementation `45731a8c` remained unchanged through the documentation-only PR head `2cfc9d43`. Full local CI and GitHub Repository checks passed. Render deployed squash merge `99ca8021f08fbd4a06917ee94ba50cebb8cc8b93` to both services after main CI passed on 20 December 2026. The worker was live at 22:17:09 UTC and web at 22:17:59 UTC. [PR CI](https://github.com/adambelton/glutton/actions/runs/50685502969) · [Main CI](https://github.com/adambelton/glutton/actions/runs/50686288131) · [Web deploy](https://dashboard.render.com/web/srv-dc5udv8u01pc73ajmehg/deploys/dep-dck56tks728c73cgqbe0) · [Worker deploy](https://dashboard.render.com/worker/srv-dc5u0mt6e07s73c502m0/deploys/dep-dck56tks728c73cgqbq0)

Web returned HTTP 200 on `/up` and the catalogue-backed landing page. Both runtimes connected to PostgreSQL, confirmed the three historical Foundation tables, and reported active business tracing, disabled native content capture and body logging, and zero RubyLLM transport retries. The direct SDK, diagnostic and legacy configuration were absent in both runtimes. The replacement worker completed ordinary jobs after the outgoing scheduler shut down. Honeycomb recorded web and worker spans tagged with the merge SHA and correlated an ordinary dispatch job's publish and process spans. The follow-up health check found both services still live and no matching missing-dependency or retired-configuration errors in the inspected logs. [Production telemetry](https://ui.eu1.honeycomb.io/glutton/environments/production/datasets/glutton-production/result/Gx-UzSutazXg) · [Worker correlation](https://ui.eu1.honeycomb.io/glutton/environments/production/datasets/glutton-production/result/tE-62j28LsUx/trace?trace_id=0792f2b85a7de8db8c29a202ce9fe274)

The local development environment was cleared of its three stale Langfuse settings. Local web and worker passed health checks after restart. No further migration-specific operational cleanup was identified. The [implementation roadmap](implementation_plan.md#ai-standardisation-and-film-analysis) tracks later increments separately.

### Registry native judgments

`FilmQualityJudge` declares Jev 1.14.0 and declares the v1 question policy directly in Ruby. The effective request is unchanged. `ObtainFilmQualityJudgment` bounds the request at 512 KiB and validates the native reply. Selection and acceptance have separate v1 versions. Only selection owns the threshold. Older recorded policies retain their original fields. Operators set a film count for controlled batches. Only misses dispatch inference.

### Ratings native judgments

`JournalEvidenceJudge` and `ProfileEvidenceJudge` declare the exact model independently. Their checks resolve whole journals and complete Profile groups respectively. `EvidenceJudgmentRequests` shares rendering, size checks, technical validation and provenance. The checks commit their own outputs. [Ratings scoring and persistence](ratings_scoring_design.md#assessment-and-synthesis-persistence)

The verification notes below describe earlier increments at their recorded revisions. Their technical accounting and allocation mechanisms were superseded by the simplification in PR #222.

### Increment 3A verification

The Registry migration passed deterministic request/response parity and the deployed assignment and concurrency regressions (16 runs, 147 assertions). Two controlled local calls exercised zero-match handling. An isolated *Black Swan* replay applied 24 qualities with assessment provenance, reproduced every selected association from the returned probabilities and deployed policy, and rejected repeat entry before dispatch. The historical assessment applied 23, with 21 in common. The old question and evidence wording differed, so that comparison combines policy differences and judgment variability.

Production Admin import of *The Holy Boy* on #216 exercised verified Wikipedia context, one successful GoodJob assignment, 25 accepted links from one assessment and a matching responded Foundation attempt. Honeycomb correlated controller, import, enqueue, processing, assignment and native judgment on a single trace. The inspected spans contained metadata and no events, model payloads, source paragraphs or credentials. The four calls totalled approximately US$0.00367 using reported usage and configured rates. Provider invoices, broader model quality, and hosted tracing for other workloads were outside this verification. [Verification evidence](https://github.com/adambelton/glutton/pull/217) · [Hosted trace](https://ui.eu1.honeycomb.io/glutton/environments/production/datasets/glutton-production/result/ck-zdCKL6de4/trace/91-ghZEuqrJb)

### Increment 3B verification

The released journal v2 and profile v1 policies passed deterministic wire parity. One approved local synthetic diagnostic produced the expected profile score of 3. It made two successful TypeSafe requests and reconciled their estimated USD 0.000065016 cost against one assessment allocation. The isolated database check confirmed removal of the synthetic guest and its technical records.

On 20 December 2026, Glutton's production web and worker ran commit `3d418a89` after main CI passed. An ordinary Ratings job evaluated one fresh rating for a dedicated synthetic guest using a prepared synthetic Glutton Profile revision and three existing catalogue qualities. The job applied one assessment with two baseline scores of 2 and one profile score of 3. The journal left all three qualities unresolved. The profile reinforced the selected dread quality.

| Evidence judgment | Input tokens | Output tokens | Estimated USD |
| --- | ---: | ---: | ---: |
| Journal v2 | 2,188 | 437 | 0.000091896 |
| Profile v1 | 1,458 | 205 | 0.000061236 |
| Total | 3,646 | 642 | 0.000153132 |

Both viewer-owned Foundation executions requested and resolved TypeSafe `jev-1.14.0`. Their two physical attempts succeeded and recorded responded delivery under the assessment's shared USD 0.02 allowance. The estimate uses the configured input token rate. Provider invoice amounts and model quality across a broader dataset were outside this canary.

Honeycomb correlated five spans across job enqueue, worker processing, the scoring operation and the two native judgments. The scoring span linked the accepted assessment and operation UUID. Both judgment spans matched their persisted execution and token counts. Inspection found metadata only and zero span events. Foundation created zero execution-content rows.

Cleanup confirmed removal of the synthetic guest, rating, assessment, scores, profile, revision, fixture synthesis, executions and attempts. No profile refresh or score reassessment remained pending for the guest. Web returned HTTP 200 after cleanup, and both services remained live on the verified commit. Production policy reconciliation remains an explicitly authorised operator workflow. [Release and local verification](https://github.com/adambelton/glutton/pull/220) · [Main CI](https://github.com/adambelton/glutton/actions/runs/50608148211) · [Hosted canary trace](https://ui.eu1.honeycomb.io/glutton/environments/production/trace/Cr-UzMCphtLL)
