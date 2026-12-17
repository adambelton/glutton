# How Glutton uses AI today

Maintainer reference for `main` at `0de7f149`, 16 December 2026.

Update this guide when each implementation increment is complete. The [AI standardisation plan](ai_architecture_standardisation.md) and [Film Analysis proposal](film_analysis_proposal.md) describe agreed future work. The [reference index](ai_and_film_analysis_references.md) identifies the authority for each document.

Glutton uses AI to judge whether sources support film qualities, interpret what a viewer's private journal or Glutton Profile says about a quality, and synthesize recurring preferences into a profile. Rails decides which qualities to accept, how to calculate scores, when to publish a profile, and what Recommendations shows. A model response supplies evidence or a proposal. The owning domain validates it and applies changes.

**How to read this guide.** Workflows and settings below were verified in code and migrations. Linked tests show which edge cases the repository exercises. Vendor documentation explains provider contracts and dependency defaults. All examples are fictional and simplified. This assessment inspected source, without running tests, reading application data or live traces, or calling a provider.

## 1. What runs and why

| Capability | Why and when it runs | Information supplied and model result | What Glutton decides |
| --- | --- | --- | --- |
| Initial film quality attribution | Produce catalogue qualities when a film is imported with usable Wikipedia context. Also available through the controlled load and explicit initial-assignment retry paths | Jev sees the film title, numbered source paragraphs, and a typed question with each quality's definition and exclusion. It returns support probabilities and usage | Registry selects qualities at or above 0.60 within individual category ceilings, rechecks source and vocabulary, and writes accepted film–quality links |
| Rating quality assessment and scoring | Interpret what a viewer values when they submit or revise a rating, and reassess when their published profile or scoring policy changes | Jev receives the rating reaction, accepted quality definitions and private journal when present. It can also judge unresolved qualities against the latest private Glutton Profile. It returns typed probabilities | Ratings interprets judgments and calculates an integer score and source for each captured quality. It atomically persists and applies the complete score set |
| Glutton Profile synthesis | Turn recurring patterns across private journals into an explainable profile. Pending work runs through a scheduled production batch or the authorized targeted refresh path | OpenAI receives film context tied to the notes and, for an incremental refresh, prior claims and surviving evidence with journal changes. It returns a narrative, conclusions with citations, and a short preview | Ratings verifies citations and source freshness, publishes an immutable revision, and requests score reassessment. It can skip a call or publish a cleared revision under deterministic rules |
| OpenAI connectivity diagnostic | Operator-initiated check of the configured OpenAI client and Langfuse instrumentation | A fixed synthetic v1 prompt requests a small response from the model specified by `OPENAI_MODEL` | The diagnostic checks for a completed response reading `OK` and emits a trace. It creates no film, rating, or profile assessment records. Its result alone does not prove hosted trace ingestion |

Recommendations ranks and displays matches by arithmetic over existing scores. It does not make a model call when opening a recommendation, dashboard or film page. TMDB, Wikidata and Wikipedia provide source data through ordinary clients. TypeSafe/Jev and OpenAI are the model integrations in the current application paths. The retired OpenAI catalogue-analysis generator and remote prompt-fetch CLI, the later film-brief experiment, and the Perplexity spike are outside the deployed baseline. The retirement record says historical Langfuse prompts and traces can remain in the hosted project. The current code does not fetch or fall back to those prompts. Existing experimental fixtures and research are distinct from active runtime features. Later re-attribution of an already accepted film set, automated editorial review and Film Analysis are proposed. [Current implementation plan](implementation_plan.md) · [Retired catalogue analysis](prompts/film_analysis/README.md) · [Registry review proposal](film_quality_review_workflow.md) · [Match calculation](../app/services/recommendations/candidate_selection/calculate_recommendation_match.rb) · [Diagnostic](../lib/ai_connection_check.rb)

## 2. Three workflows you can explain end to end

### A film arrives in the catalogue

**Illustrative example.** A viewer imports *The Last Lantern*. The source paragraph describes a lighthouse keeper unable to leave an enclosed tower during a storm. A second paragraph says nothing about a creature. Assume Jev returns 0.86 for confinement, 0.72 for isolation and 0.18 for creature threat. Also assume both supported qualities fit their category ceilings.

1. `ImportDiscoveredFilm` saves the source context supplied by Registry and queues `AssignInitialFilmQualitiesJob` when the film is ready. The assignment command checks that the film has usable sources and no accepted qualities. It snapshots the source and the version of the vocabulary it will assess.
2. `AssessInitialFilmQualities` creates one dynamic probability question per quality. The native `FilmQualityJudge` sends them as Nouls in one TypeSafe request under a system-owned Foundation execution. The scoped transport validates the response before conversion. Registry orders each category by support, breaks ties by quality ID and selects eligible entries without filling unused places. In the example it selects confinement and isolation. The model supplies no per-quality paragraph citations in this path.
3. `FilmQualityAssessment` saves the sent questions, parsed answers where available, source and vocabulary, policy, selection rationale, timing and recorded usage. The command then rechecks the source, vocabulary and accepted set before calling `Film#apply_initial_qualities!`. Both selected associations commit together. Each links to the assessment. The associated quality IDs are now available to Registry displays, Ratings and Recommendations.
4. A response can fail validation or a source can change during the call. A recordable failed assessment or completed proposal can survive without associations. If another worker has already created associations, the initial assignment stops. If no quality passes, the completed assessment has no links and the film stays eligible for explicit initial retry. Refreshing TMDB metadata or rerunning an import cannot be used as an implicit re-attribution workflow.

[Import trigger](../app/services/registry/catalogue_maintenance/import_discovered_film.rb) · [Assignment](../app/services/registry/quality_management/assign_initial_film_qualities.rb) · [Film application](../app/models/registry/film.rb#L23) · [Tests for zero matches and stale inputs](../test/services/registry/quality_management/assign_initial_film_qualities_test.rb)

### A viewer rates that film

**Illustrative example.** Riley rates *The Last Lantern* **Brilliant**, with a journal saying, “Being trapped in the tower is exactly what made this work for me.” Assume Jev yields an unambiguous journal judgment that confinement reinforces the viewer's positive reaction. Assume the published profile supports isolation, and a third assigned quality, slow pacing, has no available preference evidence.

1. Ratings saves the rating and enqueues `AssessRatingQualitiesJob`. An initial submission also publishes `RatingSubmitted` for downstream Library and Recommendations behavior. That event reports the submitted rating and precedes application of scores. Edits create a new rating record and enqueue assessment again. Changed journal text also marks profile synthesis pending.
2. `ScoreRatingQualities` loads the current rating, relevant quality definitions and current profile revision. `AssessRatingQualities` combines the evidence checks. `CheckJournalEvidence` sends typed questions about preference and execution. For qualities without a decisive journal judgment, `CheckProfileEvidence` can ask additional questions about the published profile. Unchanged compatible judgments can be reused with recorded provenance. Where neither notes nor usable profile evidence requires judgment, deterministic baseline scoring may need no model call at all.
3. `RatingQualityAssessment` validates the evidence packet, policy and question/result references. Rails interprets probabilities using configured thresholds and conflict rules. Assuming the example judgments pass, Rails writes confinement **+5** from the rating journal, isolation **+3** from the Glutton Profile, and slow pacing **+2** from the overall Brilliant rating. Jev never returns those point values. Direct judgments can also produce a negative score or zero depending on the evidence and reaction.
4. Under a rating-film lock, `Rating#apply_quality_assessment!(assessment:)` checks currentness and coverage again and applies the entire set atomically with the assessment. A stale or duplicate attempt leaves the newer accepted result intact. A provider or validation failure leaves the previous applicable set intact. After a rating edit, current reads omit the old rating revision's scores even if the new assessment is still pending. Recommendations independently computes its match from current accepted score history and catalogue qualities.

[Submit and enqueue](../app/services/ratings/rating_recording/submit_rating.rb) · [Assessment orchestration](../app/services/ratings/quality_scoring/score_rating_qualities.rb) · [Judgment interpreter](../app/services/ratings/quality_scoring/interpret_quality_evidence.rb) · [Fixed scoring rules](../app/models/ratings/rating_quality_scores.rb) · [Scoring tests](../test/services/ratings/quality_scoring/score_rating_qualities_test.rb)

### A journal change refreshes the Glutton Profile

**Illustrative example.** Riley's notes now include “Being trapped in the tower is exactly what made this work for me” about *The Last Lantern* and “The locked pumping station made the tension build” about *Water Below*. Assume OpenAI proposes that Riley often likes tension that builds in confined places, with an exact excerpt from each note, plus a short Home preview.

1. The changed journals upsert a pending `TasteProfileRefreshRequest` generation. A production GoodJob batch checks these requests every 15 minutes. A targeted refresh job is permitted for an active superuser's own profile. The service compares current journal texts by film with the current accepted revision. Identical evidence and policy can return the current revision immediately.
2. `RefreshTasteProfile` captures the private notes with film identity and source context. For an incremental run, `GenerateTasteProfile` also builds a packet of prior claims, surviving support and note changes. With enough distinct films it sends the versioned prompt and strict v2 JSON schema to OpenAI. With fewer than two distinct supporting films it prepares an empty synthesis without a provider call.
3. Rails requires a completed response, validates the proposal and verifies that each conclusion has a unique narrative anchor and exact, unambiguous excerpts from at least two distinct films. It stores citation offsets into the assessed notes. It then locks the owner and rechecks the evidence and starting profile revision. A competing publication, material journal change or invalid citation prevents publication.
4. One transaction records the proposal as `TasteProfileSynthesis`, publishes a new immutable `TasteProfileRevision` through `TasteProfile#publish_revision!(synthesis:)`, marks score reassessment pending and enqueues its job. Home reads the preview from the revision's linked synthesis, the profile page reads the accepted narrative, and Ratings uses the published profile when reassessing current scores. A valid no-pattern result can clear a prior profile. A failed response can leave the previous revision current and the request pending.

[Refresh coordinator](../app/services/ratings/taste_profiling/refresh_taste_profile.rb) · [Synthesis and validation](../app/services/ratings/taste_profiling/generate_taste_profile.rb) · [Publication](../app/models/ratings/taste_profile.rb) · [Scheduler](../config/initializers/good_job.rb) · [Response and revision tests](../test/services/ratings/taste_profiling/refresh_taste_profile_test.rb)

## 3. Who does what

- **OpenAI** runs generative inference for profile synthesis. The official `openai` Ruby SDK sends the Responses request and exposes the provider's response structure. Rails sends a strict JSON schema and still verifies the business meaning and provenance of the generated result. The connectivity diagnostic uses the same configured client with a synthetic prompt and a caller-selected model. [OpenAI Responses API](https://developers.openai.com/api/reference/resources/responses/methods/create) · [SDK configuration in Glutton](../lib/ai_configuration.rb)
- **Jev** is the judgment model used for typed questions about supplied state. A Noul answer expresses the model's estimated probability for a proposition. It does not supply an accepted association, a numeric preference score or a profile. **TypeSafe** is the provider/API serving Jev. Registry uses the native TypeSafe provider with bounded wire validation. Ratings uses `TypeSafeClient` for both evidence checks. [TypeSafe's explanation of state and questions](https://docs.typesafe.ai/introduction/quickstart.md) · [Glutton TypeSafe client](../app/services/type_safe_client.rb)
- **ProviderRequest** handles bounded HTTPS and JSON for legacy TypeSafe calls and the Registry source clients. It has no knowledge of Jev questions or acceptance rules. For OpenAI, the SDK provides the transport instead. Both execution paths enforce bounded calls, with different implementations and response contracts. [Shared HTTP implementation](../app/services/provider_request.rb)
- **Registry and Ratings** prepare domain evidence, own prompts and typed questions, interpret results, persist assessments and syntheses, and accept changes under their domain models. Active Job and GoodJob provide background execution and concurrency mechanisms. Domain code handles staleness, duplicate work, acceptance and recovery. [AI roles](ai_model_services_design.md) · [Job configuration](../config/initializers/good_job.rb)
- **Langfuse** receives AI workflow and generation observations via a dedicated OpenTelemetry exporter. It performs no inference or application validation. Ratings traces carry metadata, such as counts, model, usage and assessment or synthesis IDs, without private journals, profile text or provider bodies. Registry emits metadata-only judgment spans through application OpenTelemetry alongside domain operation traces. Neither tracing system holds the authoritative film associations, scores or published profiles. [Telemetry setup](ai_configuration.md) · [Langfuse OTLP guide](https://langfuse.com/integrations/native/opentelemetry) · [Trace implementation](../lib/activity_monitoring.rb#L155)

## 4. Configuration reference

| Setting | Where defined | How it resolves and who consumes it |
| --- | --- | --- |
| Provider | Registry/Ratings command constructors and Rails AI initializer | Registry calls `FilmQualityJudge` under `Foundation::AI::ExecutionContext`. Ratings evidence checks instantiate `TypeSafeClient` with the Ratings profile. Profile synthesis and the diagnostic take the configured OpenAI client by default. Tests can inject clients. There is no runtime provider picker in Admin. |
| Model | Registry judge declaration, `config/typesafe.json`, `config/taste_profile_synthesis.json`, diagnostic `OPENAI_MODEL` | Registry and Ratings each select `jev-1.14.0` and verify the echoed model. Profile synthesis explicitly requests `gpt-6.1-terra`. `OPENAI_MODEL` selects only the diagnostic model. A credential or router change does not update these versioned model choices. |
| Credentials | Server environment, Rails boot and deployment settings | `OPENAI_API_KEY` is supplied explicitly to the SDK by `AiConfiguration`; missing/blank prevents client creation. `TYPESAFE_API_KEY` is the TypeSafe constructor default and is checked before dispatch. Langfuse uses `LANGFUSE_PUBLIC_KEY`, `LANGFUSE_SECRET_KEY`, and `LANGFUSE_BASE_URL`. There are no secret values in repository model/prompt JSON. |
| Endpoint and routing | TypeSafe client and installed OpenAI SDK | TypeSafe fixes HTTPS host `api.typesafe.ai` and path `/v1/systemone`. Glutton leaves SDK base URL and organization/project routing implicit. Its locked SDK reads `OPENAI_BASE_URL`, `OPENAI_ORG_ID`, `OPENAI_PROJECT_ID` and optional `OPENAI_CUSTOM_HEADERS` when set; default Responses endpoint is `https://api.openai.com/v1/responses`. Treat an endpoint override as routing authorized data to another destination. Langfuse uses the configured origin and `/api/public/otel/v1/traces`. |
| Prompt and question policy | Versioned assets beside the assessment, diagnostic v1 under `lib/` | Registry v1 support contract combines wording with the live quality definition/exclusion snapshot. Ratings journal v2 and profile v1 supply typed question wording, criteria and thresholds. Profile synthesis v2 instructions and schema are loaded by the assessment. Code selects active versions. No remotely managed Langfuse prompt is loaded in these paths. |
| Structured output | TypeSafe protocol and local validators, OpenAI v2 JSON schema | Jev returns typed results keyed by the sent question IDs. OpenAI profile synthesis requests a strict named schema and validates the parsed structure, quotes, anchors and evidence in Rails. Connectivity check expects completed plain-text `OK`; it supplies no JSON schema. |
| Reasoning configuration | Profile synthesis JSON and Responses request | Profile synthesis explicitly requests low reasoning effort. The diagnostic sends no effort, so any supported behavior comes from the chosen model/provider. Typed Jev requests supply no generative reasoning controls. |
| Temperature or sampling | Neither profile synthesis nor diagnostic sets it | The OpenAI requests omit temperature and top-p. Provider/model defaults or constraints govern sampling. TypeSafe's typed judgment requests expose no temperature setting in Glutton. |
| Token, request and spend limits | `config/taste_profile_synthesis.json`, diagnostic and `config/typesafe.json` | Profile synthesis caps output at 3,200 tokens, checks a 4,000,000-byte combined input/instructions/schema boundary and explicitly disables truncation. The diagnostic requests at most 32 output tokens. TypeSafe enforces bytes and an estimated per-client USD 0.02 allowance, with 64 default calls and 4 in Ratings. Default request/response caps are 512 KiB/8 MiB, Ratings 192 KiB/2 MiB. A per-film controlled load supplies validated explicit request and cost bounds. |
| Timeouts | `AiConfiguration`, `ProviderRequest`, TypeSafe settings | OpenAI SDK timeout is 60s. HTTP transport has 5s connection and 10s write deadlines, with TypeSafe read timeout 60s and an outer 90s deadline. Langfuse uses a separate bounded export timeout. |
| Retries and rate limits | OpenAI factory, `ProviderRequest` and domain jobs | OpenAI SDK and TypeSafe HTTP transport use zero automatic retries. HTTP 429 maps to `:rate_limited` in the TypeSafe path; it does not sleep or spool on provider advice. OpenAI errors are mapped to the profile domain's provider failure. GoodJob and domain workflows manage subsequent work where implemented, including the next scheduled profile batch and explicit Registry retry. |
| Observability | `config/initializers/ai.rb`, `AiConfiguration` and `ActivityMonitoring` | Langfuse requires a complete valid configuration. Environment label defaults to Rails with `LANGFUSE_TRACING_ENVIRONMENT` override. `LANGFUSE_TRACING_ENABLED=false` disables export. Registry uses shared metadata-only native tracing. Ratings uses metadata-only legacy traces. Langfuse is disabled in test. Honeycomb operational configuration is separate. |

**Precedence.** Deployment/environment values are available before initializers. Development uses the Dotenv Rails integration. Under its normal loader, existing environment values take precedence, followed by `.env.development.local`, `.env.local`, `.env.development`, and `.env` for unset keys. The AI initializer passes application-owned timeout and retry options explicitly and does not construct its OpenAI client in test. The OpenAI SDK supplies defaults for omitted settings. The legacy client merges JSON defaults, then the workload profile and explicit overrides. Registry reads common limits and pricing, with independently declared native model and explicit operator allocations. Test code injects fakes in the execution suites. TypeSafe's constructor itself can read an environment key regardless of Rails environment, so using a test database alone does not make a live-test file safe. Most prompt, policy and model changes take effect when the application loads the deployed code. No checked-in deployment integration proved the effective, non-public environment settings of any running instance during this assessment. [Gem versions](../Gemfile.lock) · [TypeSafe configuration](../config/typesafe.json) · [Profile configuration](../config/taste_profile_synthesis.json) · [OpenAI SDK](https://github.com/openai/openai-ruby) · [AI configuration documentation](ai_configuration.md)

### Changing configuration safely

- **Change a model.** For Glutton Profile synthesis, change its model in `config/taste_profile_synthesis.json` and verify that the model supports the Responses options, strict schema, reasoning and latency/storage settings the assessment expects. For Jev, the Registry judge declaration and legacy Ratings configuration are separate model pins. Verify model echo, typed answers, pricing, budgets and judgment behaviour for the affected workload. The diagnostic's `OPENAI_MODEL` is a one-command selection.
- **Change a prompt.** Add a new numbered prompt, question policy or schema alongside the consuming assessment. Keep published versions, update `VERSIONS`/`CURRENT_VERSION` and test the effective request, captured policy and downstream acceptance. Ratings post-deploy checks compare actual policy contents. A version label alone cannot force a policy rerun. Existing film associations cannot be replaced by rerunning the initial assignment command.
- **Introduce another provider.** Today this is an implementation change. Define the missing provider-specific capability, credentials, response and failure contract. Prefer the configured client directly when it already supports the operation. Keep prompts, validation, acceptance and persistence in the owning domain; add transport only when a capability requires it and preserve the test and telemetry boundaries. Endpoint overrides and model pins should not be treated as a provider migration.
- **Check historical configuration.** For a saved film assessment, use its `input` plus `output.question_policy`, `configuration`, model and call record. For a rating assessment, check `input`, the journal policy and `output.implicit_assessment.question_policy` as applicable, provider responses, and inherited origin IDs. For a profile, follow the revision to its synthesis and inspect `input` and `output.synthesis` for requested and returned model, settings, prompt/schema/version and usage. Older records can lack new fields. Deterministic outcomes and work that reused evidence can have no effective new model call. Historical secret values and some SDK defaults are intentionally absent. Use the deployed commit and dependency lock to recover omitted defaults when needed.

[Versioning and test conventions](ai_model_services_design.md) · [Policy reruns](assessment_reruns.md)

## 5. Data and execution flow

### Domain responsibilities and shared infrastructure

```mermaid
flowchart LR
    RE["Registry attribution"] --> RJ["Native FilmQualityJudge and Foundation"]
    RJ --> JEV
    RJ -.-> OT["Shared OpenTelemetry"]
    RA["Ratings evidence assessment"] --> TS["TypeSafeClient"]
    TS --> HTTP["ProviderRequest"]
    HTTP --> JEV["TypeSafe API runs Jev"]
    PR["Ratings profile synthesis"] --> OA["Configured OpenAI SDK"]
    DIA["Operator connectivity check"] --> OA
    OA --> GPT["OpenAI Responses"]
    RE --> RM["Registry owns accepted film qualities"]
    RA --> SM["Ratings owns applied score sets"]
    PR --> PM["Ratings owns published profile revisions"]
    J["Active Job / GoodJob"] --> RE
    J --> RA
    J --> PR
    PM --> J
    RA -.-> LF["AI workflow and generation spans to Langfuse"]
    PR -.-> LF
    DIA -.-> LF
```

### How configuration becomes a request

```mermaid
flowchart LR
    E["Server environment and development Dotenv"] --> O["Rails initializer configures SDK client and OTLP exporter"]
    E --> T["TypeSafe constructor reads credential"]
    C["TypeSafe JSON defaults"] --> M["Merge workload profile then explicit limits"]
    M --> T
    Q["Versioned Registry or Ratings question policy + domain evidence"] --> JR["Typed question request"]
    T --> JR
    E --> F["Foundation RubyLLM configuration"]
    C --> F
    F --> JR
    S["Synthesis JSON, v2 prompt/schema, approved private evidence"] --> OR["Bounded strict-schema Responses request"]
    O --> OR
    D["Diagnostic v1 text and OPENAI_MODEL"] --> DR["Small operator-initiated Responses request"]
    O --> DR
```

### How evidence becomes accepted state

```mermaid
flowchart LR
    F["Initial import or retry"] --> FJ["Native Jev support and durable attempt"] --> FE["Commit film assessment"] --> FC["Recheck source and vocabulary"] --> FA["Accept initial links"]
    R["Submitted rating or reassessment"] --> RJ["Jev judgments, reuse or baseline"] --> RC["Validate and recheck rating"] --> RA["Commit assessment with score set"]
    P["Pending private journal change"] --> PJ["OpenAI synthesis or deterministic empty result"] --> PC["Validate citations and recheck owner"] --> PA["Commit synthesis with revision and reassessment"]
    FA --> READ["Authorized shared reads"]
    RA --> READ
    PA --> READ
    PA --> R
```

### What Langfuse observes

```mermaid
flowchart LR
    D["Domain orchestration starts workflow span"] --> G["Provider generation span"]
    G --> A["Model, usage, error class and permitted payload fields"]
    D --> R["Set persisted assessment, synthesis or revision ID when available"]
    A --> O["Dedicated OpenTelemetry provider and batch exporter"]
    R --> O
    O --> L["Langfuse"]
    D --> DB["Separate Rails transaction establishes accepted state"]
    N["General request/job spans, where enabled"] --> H["Separate Honeycomb operations tracing"]
```

### Storage and compatibility

Production Increment 1A uses the existing PostgreSQL tables and foreign keys through explicit Rails mappings. The prepared Increment 1B code uses conventional Rails mappings on the renamed storage. Use the extractor and application build matching the deployed schema. [Coordinated cutover](operations/ai_storage_cutover.md) The [standardisation plan](ai_architecture_standardisation.md#naming-standardisation-and-storage-compatibility) lists the mappings and retained contracts. Historical evidence keeps its original JSON keys and IDs, including inherited assessment links. Existing Langfuse attributes and catalogue snapshot consumers keep their published names.

## 6. Operations and troubleshooting

| Start with | What to check | What the records can establish |
| --- | --- | --- |
| Import completed but a film has no qualities | Confirm usable source context, absence of existing links, and that the `registry_assignment` queue is processed. Registry batch logs warn on no qualities, unavailable sources and per-film failures. Check latest `FilmQualityAssessment` and any linked `FilmQuality` rows | A completed zero-match assessment explains an empty set. A failed assessment can identify a validation/provider reason. A completed assessment without links can be stale, rejected at application or legitimately empty; inspect selection and operational outcome before retrying |
| Rating has no new scores | Assess queue state, current rating revision, quality membership, policy and profile target. Look for an applied `RatingQualityAssessment` joined to `RatingQuality` and inspect the job/trace | Saved complete score sets retain assessment provenance. A missing assessment can mean no qualities, it was already covered, provider/validation failure, or rollback due to staleness. It does not establish which happened alone |
| Profile preview is stale or empty | Check the pending `TasteProfileRefreshRequest` generation and job state, then latest `TasteProfileRevision` and linked synthesis. Check the worker's sanitized profile failure count by reason and trace. Inspect whether there was enough distinct evidence or a valid no-pattern/cleared result | A published empty revision can be valid. A failed attempt can preserve the previous publication and pending request. The profile preview and full text remain tied to the same published revision and linked synthesis |
| Provider failure or invalid structured response | Correlate operation, job, trace and record IDs. Separate missing credentials, byte/budget guards, rate limit, timeout, malformed JSON, wrong model/answers, and domain validation such as an invalid citation. Keep production request bodies, private notes, credentials and exception details out of ticket or chat output | Registry can retain safe reason and recordable parsed responses. Ratings and profile rollback patterns leave failed attempts in operational signals rather than domain assessment or synthesis tables. Job failure and provider billing are separate facts |
| Usage and cost | Look at recorded validated TypeSafe usage and calculated input cost or successful profile synthesis input/output usage. Check Langfuse observations where enabled and distinguish absent evidence from zero calls | TypeSafe estimates cost from configured input price, flags incomplete call usage in Registry, and cannot reconcile a provider bill. Profile records token counts for accepted synthesis with no separate application cost ledger. A timed-out call may still be billed |
| Trace missing from hosted Langfuse | Check configured environment/project, exporter enablement, trace ID, and observation time range. Compare against prerequisites and operational logs. Inspect the hosted trace only when authorized for the project's data | Export is optional and best-effort. A successful app transaction or connectivity task does not establish that the hosted system ingested the trace |

### Commands and tests

From a configured **development or test checkout**, the following existing commands inspect task availability or run ordinary stubbed test files. The suite commands write to the isolated test database as normal tests do. They were provided for future use and were not executed in this assessment.

```sh
bin/rails -T ai
bin/rails test test/lib/ai_configuration_test.rb test/services/provider_request_test.rb test/services/type_safe_client_test.rb
bin/rails test test/services/registry/quality_management/assign_initial_film_qualities_test.rb test/jobs/registry/assign_initial_film_qualities_job_test.rb
bin/rails test test/services/ratings/quality_scoring/score_rating_qualities_test.rb test/jobs/ratings/reassess_rating_qualities_job_test.rb
bin/rails test test/services/ratings/taste_profiling/refresh_taste_profile_test.rb test/jobs/ratings/refresh_taste_profiles_job_test.rb test/integration/activity_monitoring_test.rb
```

- `bin/rails -T ai` lists the configured diagnostic task and leaves provider credentials and connectivity untested. For a read-only configuration check, inspect the checked-in settings, confirm which credential names are present without printing their values, and use config tests for endpoint/timeout behavior.
- `bin/rails ai:check` is the existing **live** OpenAI/Langfuse diagnostic. It needs an explicit `OPENAI_MODEL`, the OpenAI key and a complete Langfuse configuration. Run only for an authorized live check. It does not test that the configured synthesis model, Jev credentials or hosted trace ingestion work. Inspect the diagnostic trace separately if confirming ingestion.
- The repository's `test/live/` files, documented operator assignment commands, and manual profile refresh can call providers. They are outside the stubbed suite above. The Registry no-qualities Admin view and assessment evidence can be used to inspect the current catalogue where authorized. A retry or manual refresh belongs to the owning workflow after determining why the prior attempt failed.
- For database investigation, use a read-only connection and select record IDs, relationship keys, status, reason, model, trace ID, aggregate usage or timestamps where applicable. Avoid selecting whole `input` or `output` objects into logs. Those records can contain source snapshots and private journal text.

[Diagnostic task](../lib/tasks/ai.rake) · [Development workflow and opt-in live checks](development.md) · [Operational reruns](assessment_reruns.md) · [Configuration and exporter checks](../test/lib/ai_configuration_test.rb)

## 7. What is consistent and what differs

| Concern | Shared convention | Deliberate difference or gap |
| --- | --- | --- |
| Assessment and acceptance | The owning domain constructs and validates a proposal. A model-owned action accepts the result under freshness rules | Registry's assessment is committed separately. Ratings scoring commits the assessment and full score set together. Profile synthesis commits the synthesis, revision and reassessment work together. These differences serve useful recovery or product invariants |
| Assessment history and revision ownership | Domain rows preserve provenance appropriate to the accepted result | Registry holds assessment history but no versioned accepted quality sets. Ratings preserves applied score sets against immutable-in-workflow rating revisions. A profile revision is explicit, read-only and owns accepted text |
| Prompts and model settings | Versioned assets live with their domain code. Relevant non-secret settings and response data are stored with saved assessments and syntheses | TypeSafe uses a central model pin and per-workload guardrails. Profile synthesis uses its own JSON configuration and Responses schema. The diagnostic uses an environment-selected model and its own prompt |
| Provider integration and observability | Timeouts, bounded requests, sanitized errors and AI spans exist | TypeSafe uses custom typed HTTP transport with budget enforcement. OpenAI uses its SDK. Exported payloads vary intentionally by data sensitivity. No common record covers every physical call, unsuccessful attempt or provider invoice |
| Failure and retry | Rejected work preserves accepted state | Registry can retain failed assessments and retry unassigned films. Ratings may have no assessment for provider failure or rolled-back work. Profile refresh can retain a pending request and retry next pass. Duplicate application protections are stronger than physical-call deduplication |

**Possible maintenance task.** Standardize the documentation and test contract for execution results and acceptance across Registry and Ratings. Define common terms for logical request, provider attempt, assessment, synthesis, evaluation, applied result and trace correlation; publish which failures and settings each workflow records; require stubbed checks for privacy, freshness, retries and apply behavior. Start with conventions and a shared metadata contract only where two workflows demonstrably need the same fields. Preserve each domain's existing transactions, retention and revision rules. This is a proposed future task, separate from current delivery.

## 8. Glossary

| Term | Meaning in Glutton today |
| --- | --- |
| **AI service** | An application capability using a model, such as Registry's quality assessment or Ratings' profile synthesis. It includes domain evidence and validation in addition to the provider call |
| **Agent** | A term used in editorial experiments and future designs. The implemented paths above are controlled assessment operations with configured inputs and calls, without an autonomous tool loop |
| **Provider** | The external API integration serving inference, currently TypeSafe for Jev and OpenAI for generative synthesis |
| **Model** | The requested inference model selected by configuration or by the diagnostic. Also a Rails term for a domain record, distinguished by context |
| **Prompt / question policy** | Versioned instructions or typed questions and criteria kept beside the domain assessment. A policy can also carry deterministic interpretation thresholds |
| **Assessment** | A domain operation that examines evidence, yielding a proposal or deterministic result. It can complete without a provider call |
| **Synthesis** | A coherent proposal built from evidence. `TasteProfileSynthesis` retains the proposed profile and its provenance, and `TasteProfileRevision` holds the published profile |
| **Evaluation** | Measurement of AI capability performance against defined criteria |
| **Accepted information** | The current film associations, applied rating-quality scores or published profile revision that application reads treat as authoritative |
| **Revision** | A successor record preserving a previous rating or profile. Registry's film-quality associations themselves have no accepted-set revision record |
| **Evidence** | The authorized input and provenance used for a judgment. Examples are a Wikipedia source revision, a rating journal excerpt, a published profile revision, or the originating assessment for a reused judgment |
| **Structured output** | Machine-readable provider responses. TypeSafe returns typed answer entries. OpenAI profile synthesis returns JSON against a schema and the application checks its content and evidence |
| **Jev / JEV** | TypeSafe's judgment model Glutton asks about evidence and preferences |
| **TypeSafe** | The System One API provider and the protocol implemented by Glutton's client for Jev |
| **Langfuse** | The legacy destination for scoped AI traces. Registry uses the shared OpenTelemetry pipeline to Honeycomb in production. It does not publish or authorize domain results |

## 9. Evidence and verification limits

- **Verified in the repository.** These workflows, request settings, guards, persistence contracts and job wiring are present at the stated commit. The architecture diagrams show those paths. [Domain and AI service rules](ai_model_services_design.md) · [Deployment and workflow documentation](development.md)
- **Established by test assertions.** The linked cases exercise source changes and zero-match attribution, scoring rollback and supersession, profile citation validation and stale results, and redacted operation/AI trace separation. The Increment 1A Rails and browser suites exercised these regression cases with stubbed provider responses. [Registry assessment storage tests](../test/models/registry/film_quality_assessment_test.rb) · [Rating assessment tests](../test/models/ratings/rating_quality_assessment_test.rb) · [Monitoring tests](../test/integration/activity_monitoring_test.rb)
- **Documented intent.** Later re-attribution and editorial approval of an already accepted film set are documented designs. They cannot be operated through the initial-assignment retry. [Registry workflow proposal](film_quality_review_workflow.md)
- **Provider and runtime boundaries.** Official references confirm the request families and supported concepts. See the [Registry live results](#live-positive-attribution-and-hosted-trace) for verified tenant behaviour and hosted ingestion on that workload. Model quality across workloads and provider invoices require separate evidence. [OpenAI Responses](https://developers.openai.com/api/reference/resources/responses/methods/create) · [TypeSafe quick start](https://docs.typesafe.ai/introduction/quickstart.md) · [Langfuse OTLP](https://langfuse.com/integrations/native/opentelemetry)


## Foundation AI

`Foundation::AI` owns the RubyLLM connection configuration, execution correlation, accounting, content policy and tracing. Registry initial quality assessment is the first workload using native RubyLLM. Synthetic specialists exercise the shared integration in [Foundation execution tests](../test/services/foundation/ai/execution_context_test.rb).

### Running a specialist

Define the specialist in the domain that owns its output. Supply an explicit model and provider, choose the protocol where relevant, and version the instructions, schema and workload policy alongside it. Foundation uses the existing `OPENAI_API_KEY` and `TYPESAFE_API_KEY`. Missing keys permit Rails boot and cause local rejection on use. Chat and judgment have no implicit default model. The native client defaults to a 5-second connect timeout, 60-second request and stream idle timeouts, and zero transport retries. These defaults are independent of the current TypeSafe client's elapsed deadline. Transport bodies are never logged by the Foundation client. Native Rails usage ledger persistence is disabled.

```ruby
class SummarizeSample < RubyLLM::Agent
  model "gpt-4.1-mini", provider: :openai, protocol: :chat_completions
  instructions "Summarize the supplied sample in one sentence."
  schema do
    string :summary
  end
end

class AssessSample < RubyLLM::Judge
  model "jev-1.14.0", provider: :typesafe, assume_model_exists: true
end

summary = Foundation::AI::ExecutionContext.new(
  user: viewer, business_operation_id: operation_uuid, specialist: SummarizeSample,
  specialist_operation: "summarize_sample",
  instruction_version: "1", schema_version: "1", configuration_version: "1"
).run { SummarizeSample.new.ask(sample_text) }

questions = sample_labels.to_h do |label|
  [label.id, { type: :probability, instructions: label.question }]
end
judgment = Foundation::AI::ExecutionContext.new(
  user: viewer, business_operation_id: operation_uuid, specialist: AssessSample,
  specialist_operation: "assess_sample",
  instruction_version: "1", configuration_version: "1"
).run { AssessSample.judge({ sample: sample_text }, questions: questions) }
```

The named specialist class supplies its identity and static request metadata through RubyLLM's public `model` reader. The context is transient. Give it an internal `business_operation_id` UUID shared across related calls or jobs and a code-defined `specialist_operation` naming the work assigned to that specialist. Several specialists can share the UUID. Give each specialist call its own context and each invocation its own execution. Pass `user: nil` explicitly for system-owned inference. Validate and apply the result in the owning domain after `run` returns. [Increment 3 gates](ai_architecture_standardisation.md#increment-3-behavioural-parity)

For an explicit override, provide the exact provider and model once and forward the yielded keywords to the native API. Foundation checks the resolved pair before dispatch. With an agent constructor override, pass the protocol too when required because RubyLLM replaces the declared chat options. For a judge, forward the same yielded keywords to `Judge.judge`.

```ruby
context.run(provider: :openai, model: "gpt-4.1-nano") do |**selection|
  SummarizeSample.new(protocol: :chat_completions, **selection).ask(sample_text)
end
```

The execution records the requested provider and model when statically known and the resolved initial provider and model when RubyLLM reaches the invocation boundary. Each attempt records its own provider and model, including fallback candidates. RubyLLM evaluates dynamic selectors. If a dynamic model remains unknown after a preflight failure, the context raises a sanitized error and leaves no rejected execution row. Support for recording those unresolved rejections is deferred until a workload needs it.

### Persistence and recovery

An execution is one logical model round or judgment. Each retry or fallback is a separate attempt under that execution. A tool can trigger later model rounds with separate execution IDs, all sharing the business operation UUID. PostgreSQL assigns UUIDs before dispatch. Each attempt finishes by conditional update of its pending row, so duplicate completion cannot overwrite or count it twice. Reported cost takes precedence over a RubyLLM pricing estimate when available. Before writing an attempt, Foundation keeps each valid token count that fits a nonnegative PostgreSQL bigint. It stores costs at the existing ten-decimal scale. Out-of-range or malformed costs and positive amounts that would round to zero leave both cost and source null without affecting the outcome or valid counts. Use null for unknown costs and zero for a known zero. Derive totals from attempts and account for missing values when reporting them. Recognised provider request headers and response IDs occupy separate nullable columns.

Use an autocommit boundary on the application database. Commit the captured business inputs first, call the specialist without a database transaction, then use a short transaction to recheck the inputs and apply the result. A later rollback leaves technical history intact. Failed local preflight can leave a rejected execution with no attempts. An attempt reservation marks entry into the observed transport attempt before provider dispatch. A network timeout or abrupt interruption can leave delivery unknown even if the provider processed the request. No transaction spans PostgreSQL and the provider, so exactly-once delivery cannot be guaranteed.

`Foundation::Errors::ExecutionUnavailable` stops dispatch when admission or accounting fails and may indicate a successful external call whose result was never persisted. Treat it as a reconciliation outcome, including when an account disappeared. Do not attach a blind job retry. Inspect old `running` executions and `pending` attempts using execution and trace IDs, the available response identifiers and provider billing. Rows alone cannot establish whether to retry. Foundation does not automatically reconcile or redispatch them. `Foundation::Errors::InvocationFailed` reports a sanitized technical reason. Preserve that boundary when translating errors for a workload.

### RubyLLM upgrade gate

RubyLLM 2.2.3 emits native spans for agent, chat, judgment and tool activity. Public `Chat#generate` groups a model round including fallbacks and exposes the selected provider and model through public readers. The judgment event begins after native configuration and model resolution. The supported persisted paths are chat rounds and judgments inside a Foundation context. Unscoped calls still use the application client and telemetry configuration and produce no Foundation execution rows.

The pinned internal usage tracker calls `start` inside the Faraday retry loop before dispatch. Foundation binds that native entry to a durable attempt. `fail_attempt` preserves the delivery error and whether usage was observed before RubyLLM normalizes failed usage. `succeed` exposes the raw response for optional provider identifiers. The private `finish` hook updates the attempt for the same entry. Public usage events run after completed attempts and lack the identity needed to replace these hooks.

Before accepting a RubyLLM version change, review those hook and event call paths against the candidate source and require `bin/rails test test/services/foundation/ai/execution_context_test.rb` and normal CI to pass. In particular, verify that failed attempt admission prevents dispatch, attempts stay correlated through retry and fallback, interrupted calls stay reconcilable, usage is counted once, and unscoped calls remain unaffected. A compatible method signature alone does not establish that the native dispatch path still visits the hook. Reassess each temporary TypeSafe compatibility extension against the candidate release. [TypeSafe upgrade checks](rubyllm_typesafe_compatibility.md#upgrades-and-increment-3b)

### Private execution content

Capture defaults to disabled. The explicit `capture_content: true` workload policy requires an owner and a caller-selected `capture_input` snapshot. Store only the approved evidence or an opaque reference to immutable, separately authorised domain evidence. The captured output is the native result projection, and the input snapshot can omit prompt, wire or tool details. Retention is insufficient for exact request replay. No production workload enables capture.

Read and purge stored content through `ExecutionContent.read_for!(user:, execution_id:)` and `delete_for!` with the authenticated owner. Query access checks both the account ID and the deletion replay identity. Independent content deletion keeps execution metadata. Account closure cascades through execution, attempts and content. Restore replay uses the same account deletion path and database cascade. An invocation with a deleted owner cannot recreate these records. Keep content tables and private metadata out of shared development data and exports. [Development data rules](development.md#operational-data)

The schema can store content under a system-owned execution, but the current capture and content access interfaces deliberately require user ownership. Film Analysis will establish an explicit system-authorised capture and access mechanism when its authorisation and evidence retention are agreed. System and user content may have different lifecycles and retention policies. System evidence must use system ownership and must never be assigned to a placeholder account.

### Native tracing and exporters

Native RubyLLM tracing uses the application's OpenTelemetry provider. Export is optional and independent of execution persistence. The application pipeline accepts operation, Active Job and native RubyLLM spans, strips exception events and descriptive status text, and excludes untrusted native response and tool identifiers from export. Trace identifiers correlate execution rows with model spans. Use the existing job and domain-event trace propagation across process boundaries. Set the business operation UUID in job arguments where the business operation spans jobs.

Existing Honeycomb configuration remains supported. For another compatible OTLP HTTP/protobuf destination set `OTEL_EXPORTER_OTLP_TRACES_ENDPOINT` to the full trace endpoint and `OTEL_EXPORTER_OTLP_TRACES_HEADERS` as required. Explicit OTLP endpoint configuration takes precedence over the Honeycomb shortcut. With neither configured, native instrumentation runs with local trace context and no exporter. The legacy scoped Langfuse traces continue for Ratings and the OpenAI connectivity diagnostic. Registry uses the shared native pipeline. [Operational verification](operations/third_party_services.md#native-ai-traces)

### Registry native judgments

The Registry assessment owns version 1 state, question wording and criteria. The judge inherits directly from `RubyLLM::Judge`, declares the provider and exact model, and receives structured film knowledge and the current vocabulary as native dynamic questions. The captured legacy fixture and native wire test agree byte for byte, including the evidence policy, question IDs, `noul` types and both criteria. The response test verifies identical thresholds, category limits, probabilities, selected IDs and business usage. [Judge](../app/services/registry/quality_management/film_quality_judge.rb) · [Compatibility suite](../test/services/registry/quality_management/film_quality_judge_compatibility_test.rb)

Registry's judge supplies one effective default workload. The operator-only `LoadFilm` validates explicit per-film allocations and passes effective settings to the same assignment command. `LoadFilms` checks the batch spend allocation before loading any film. Both paths carry decimal amounts into the request budget, which reserves and reconciles costs with decimal arithmetic. The assessment converts monetary fields to JSON numbers for the existing business record. The pre-dispatch estimate is a conservative allowance. Actual billed amounts remain provider facts.

The provider-independent Foundation context persists each attempt reserved before dispatch. RubyLLM supplies typed parsing, usage and native costs. The scoped compatibility boundary validates raw System One data before the native parser finalizes the attempt. Technical usage can survive a rejected reply. An unverified echoed model retains reliable counts with unknown estimated cost. Registry retains its original request, parsed responses and completed-call-only business totals. The execution UUID is stored in the business assessment and the native span. Execution content capture is disabled. Technical history and the immutable assessment commit before acceptance. [Safeguards and removal criteria](rubyllm_typesafe_compatibility.md)

Ratings still uses `TypeSafeClient` for journal and profile questions and its live operator test. The configured OpenAI SDK still serves profile synthesis and the OpenAI connectivity diagnostic. `ProviderRequest` still serves TypeSafe legacy calls and the non-AI Registry source clients. Retire the legacy TypeSafe execution path after 3B and diagnostic verification. Retire the OpenAI path after 3C and its diagnostic review. The Ratings migration needs its own fixtures for both phases, budget sharing and reused answers. Keep any reused wire boundary scoped to the active workload and verify the existing Ratings privacy contract.

### Controlled live verification

After architectural review and separate approval, make two calls through the normal native Registry assignment entry point with synthetic films in a disposable non-production database. Use the approved non-production TypeSafe key. Send only a synthetic title, Wikipedia-shaped synthetic paragraphs and a small synthetic quality vocabulary, with one request per film. Confirm endpoint acceptance, exact echoed model, typed probability answers, the system execution and single attempt, usage/cost and absence of execution content. Verify correlation and payload redaction in the already-approved non-production OTLP destination. Attribute differences between independent responses to separate judgments and assess them only for contract validity. Remove the disposable local data after recording metadata-only results.

At 4,000 input tokens per call, the posted Jev 1.14 rate of $0.042 per million input tokens gives a total estimate of $0.000336 for two calls. Target payloads below 8 KiB and pass a $0.001 per-call preflight allowance with zero transport retries. Report the actual input counts and estimate afterward. Actual provider billing and hosted ingestion require separate verification. [TypeSafe models and pricing](https://docs.typesafe.ai/go/models.md)

On 17 December 2026 the normal Registry command accepted two live `jev-1.14.0` judgments in the local development catalogue at reviewed code `f38eaa5b`. Both films were unassigned. Each completed one call with 235 typed probability answers and persisted a system-owned execution and attempt. Both replies yielded zero supported qualities, matching the prior assessments and the existing threshold and category rules. Neither film gained accepted links.

| Film | Assessment | Requests | Input tokens | Output tokens | Estimated USD |
| --- | ---: | ---: | ---: | ---: | ---: |
| The Communion Girl | 4835 | 1 | 20,046 | 4,596 | 0.000841932 |
| The Wrath | 4836 | 1 | 19,579 | 4,596 | 0.000822318 |

Direct database reads matched the business and technical usage and costs. The second call admitted 96,388 request bytes, reserved $0.008268624 against the $0.02 allowance before dispatch, and reconciled to $0.000822318. The in-memory OpenTelemetry exporter correlated the operation, judgment and execution without emitting assessment content. Foundation did not capture content. The combined local estimate was $0.001664250. Production rollout, hosted trace receipt and live creation of accepted links are separate verification evidence.

### Production verification

The web and worker deployed `5bb80919` on 17 December 2026 after main CI passed. Render's CI gate waited on the post-deploy check while that check waited on Render. Standard deploys were started for the exact merged commit without changing deployment settings. The existing post-deploy workflow then succeeded. Production `/up` returned HTTP 200. The database receipt was recorded at 11:13:22 UTC with zero Ratings reassessments and zero Glutton Profile refreshes queued. The worker heartbeat was current. Render showed no error or fatal entries on either service in the verification window, and GoodJob recorded no errors in the production check. [Merge](https://github.com/adambelton/glutton/pull/216) · [Main CI](https://github.com/adambelton/glutton/actions/runs/50037311094) · [Post-deploy](https://github.com/adambelton/glutton/actions/runs/50038721591)

The deployed process confirmed the configured TypeSafe credential, the `jev-1.14.0` judge pin, zero retries and metadata-only OpenTelemetry configuration. At rollout the ten sourced films with no accepted qualities already had completed zero-match assessments. The initial smoke call was deferred until an eligible new film could be imported. The follow-up below closes live verification. The automatic deployment gate remains a separate operational issue. [Deployment workflow investigation](operations/third_party_services.md#production-deployment-gate)

### Live positive attribution and hosted trace

On 17 December 2026, the deployed code ran the normal initial-assignment entry point for *Black Swan* in an isolated local development database. The fixture copied public film evidence and the quality vocabulary. Historical selections were read for comparison. The one native TypeSafe `jev-1.14.0` judgment applied 24 qualities. Recomputing the threshold, ranking and category caps from the returned typed answers reproduced every accepted association. All associations pointed to the new assessment. Direct reads correlated assessment 1 with its system-owned Foundation execution and sole successful responded attempt. A repeat entry was rejected before dispatch. The deployed assignment and concurrency regression tests passed with 16 runs and 147 assertions.

The historical assessment applied 23 qualities, with 21 in common, three newly selected and two omitted. Both assessments used `jev-1.14.0` and a 0.60 minimum support. The historical question, false-criterion and evidence-policy wording differed from the deployed policy. The comparison therefore combines policy differences with judgment variability. The independent selection check establishes that the deployed code applied its configured policy to the returned answers.

On the same day, Admin imported *The Holy Boy* (2025, TMDB `1092936`) after confirming it was absent from production, classed as Horror by TMDB, available through Shudder in the US and backed by a verified Wikipedia plot revision. The deployed `5bb80919` web process acquired and stored the source, and the worker processed one `registry_assignment` job `7fbde6b1-879a-4d11-9bb4-6de417757456` with no error. Direct production reads showed 25 accepted associations on film `4836`, all from assessment `4835`, and one successful, responded Foundation attempt `fa413454-6a53-4dfc-8099-6c77b60cb0b8`. The business, execution and attempt records agreed on the model, usage and estimated cost. Render web and worker returned no error or fatal logs, or assessment-failure warnings, between 12:48:30 and 12:50:00 UTC. [Production film](https://glutton.watch/admin/films/4836) · [Shudder availability via Prime Video](https://www.primevideo.com/detail/0LFS6QI0ZG3ZBR38JCHJEO7YP1?tr=us)

Honeycomb received production trace `2b8adb7b9719bb0b792587ebb86b00eb`. The controller span parented both the import and GoodJob publish spans. The publish span parented processing, processing parented Registry assignment, and assignment parented the RubyLLM judgment. The assignment span carried film `4836` and assessment `4835`. The judgment span `a42106f13fb8c58f` matched Foundation execution `96eb15f1-2cc1-4985-9184-a0f748f9463b` and business operation `27bd37cb-0388-44b8-81c6-d408f0aaf4f3`. It showed TypeSafe, `jev-1.14.0`, 532.5 ms and the persisted token counts. GoodJob's publish and process spans recorded OK. The Registry operation and native judgment span status was unset. The durable records confirmed success. The inspected spans had zero events and contained no prompts, source paragraphs, request or response bodies, or credentials. Foundation content capture was also absent from both replay and production. [Hosted production trace](https://ui.eu1.honeycomb.io/glutton/environments/production/datasets/glutton-production/result/ck-zdCKL6de4/trace/91-ghZEuqrJb) · [Native judgment span](https://ui.eu1.honeycomb.io/glutton/environments/production/datasets/glutton-production/result/ck-zdCKL6de4/trace/91-ghZEuqrJb?span=a42106f13fb8c58f)

| Film | Requests | Input tokens | Output tokens | Estimated USD |
| --- | ---: | ---: | ---: | ---: |
| Black Swan, isolated development | 1 | 27,115 | 4,596 | 0.001138830 |
| The Holy Boy, production | 1 | 20,656 | 4,596 | 0.000867552 |
| Follow-up total | 2 | 47,771 | 9,192 | 0.002006382 |
| Increment 3A live verification total, including the earlier two local calls | 4 | 87,396 | 18,384 | 0.003670632 |

These costs use reported input tokens and the configured Jev input rate. Actual provider invoices were outside verification. The production trace verifies Registry on the shared pipeline. Ratings and the legacy diagnostic still have their own migration and hosted verification gates.
