# AI artefact contracts and cutover design

**Status** Approved cutover baseline for Slices 4B–4E. Slice 4A is complete. Review the implementation slices in sequence.  
**Baseline** Merged main `c6e6c07e` (#225), with the same tree as exploratory baseline `5e9e4fea`. Production retirement was recorded at `99ca8021`. This review used source, migrations and tests. Production row counts, live constraints and job populations were outside the review.

The [implementation specification](ai_artefact_implementation_plan.md) governs D1–D5. The exploratory report correctly identified Registry’s durable candidate, Ratings’ existing answer reuse and Profile’s immutable publication history. Its recommendations to defer independent judgment storage and keep Ratings and Profile proposals inside the application transaction are superseded by D1 and D4. Ratings reuse currently starts from the latest *applied assessment*, which limits which earlier successes are visible. The plan’s reference to a prior source “evaluation” describes a legacy JSON key. New dependencies refer to the originating validated result. The earlier product and Registry guidance that omitted accepted-set history conflicts with D3. The revised guidance preserves historical scoring ownership and records retained Registry sets as agreed future behavior. [Product brief](product_brief.md#53-sources-accepted-changes-and-historical-scores) · [Registry requirements](film_quality_requirements.md#historical-score-records)

## Current implementation inventory

This inventory records the 4A starting point. For the 4B implementation and the incompatible release boundary see [Registry operations and reader changes](operations/registry_attribution_cutover.md).

| Workload | Entry points and producers | Persisted shape, acceptance and recovery |
| --- | --- | --- |
| Registry | Catalogue loading and `AssignInitialFilmQualitiesJob` reach `AssignInitialFilmQualities#call`. It admits sourced, unassigned films and captures the ordered vocabulary. `AssessInitialFilmQualities#call` renders the film title, Wikipedia paragraphs, evidence policy and quality questions, calls `FilmQualityJudge`, validates the complete native response and selects by category. | `FilmQualityAssessment` stores requests, provider call bodies, support, selection decisions, captured source/definitions/categories and completed/failed status. It commits under a film lock before application. A second transaction locks the film and the vocabulary tables in SHARE mode to protect membership, rechecks the vocabulary and calls `Film#apply_initial_qualities!` for source and initial admission. `FilmQuality` rows are authoritative and may carry a same-film assessment link or a manual/unlinked origin. A rollback leaves the proposal. Zero matches leave the film unassigned and eligible for a repeat. |
| Ratings scoring | `AssessRatingQualitiesJob` and `ReassessRatingQualitiesJob` reach `ScoreRatingQualities.call`. An advisory session lock serializes the same rating without a write transaction over inference. `AssessRatingQualities` coordinates `CheckJournalEvidence`, then `CheckProfileEvidence` for unresolved definitions. `EvidenceJudgmentSession` collects new requests/responses and defers ownership of reuse to the scoring path. | `RatingQualityAssessment` stores decisions, notes, definitions, both checks’ calls/policies/responses and source assessment IDs. The record and the score rows commit together. `Rating#apply_quality_assessment!` locks the rating film and rechecks latest rating, chronological coverage, active policy and inherited journal evidence. Policy reconciliation also checks the current profile and live definitions. Ordinary profile reassessment can preserve the earlier accepted definition snapshot. The retry for `:explicit_evidence_changed` carries prior content in memory. A profile call or write failure can lose a successful journal judgment. Latest assessment *with rows* is applied. |
| Glutton Profile | Pending journal dispatch, authorized profile reconciliation and superuser self-refresh use `RefreshTasteProfileJob` and `RefreshTasteProfile`. Under the active owner lock, capture current ratings joined to films and the current revision. `GenerateTasteProfile` compares notes per film with `NoteComparison`, builds the prior claims and changed/uncited note context, invokes `TasteProfileSpecialist` and validates citations. | `TasteProfileSynthesis` stores the rendered request, parsed result and processed narrative, evidence, summary, annotations, provenance and prior basis. `TasteProfileRevision` copies the published text, annotations and note projection. Its unique same-profile synthesis link and descending revision ID already establish publication and history. Under the owner lock, `record_and_apply` checks head and projected evidence, writes synthesis/revision and marks/enqueues reassessment in one transaction. Failure leaves the previous revision current but loses the generation. |

[Registry assignment](../app/services/registry/quality_management/assign_initial_film_qualities.rb) · [Film](../app/models/registry/film.rb) · [Ratings orchestration](../app/services/ratings/quality_scoring/score_rating_qualities.rb) · [Rating acceptance](../app/models/ratings/rating.rb) · [Assessment validation](../app/models/ratings/rating_quality_assessment.rb) · [Profile refresh](../app/services/ratings/taste_profiling/refresh_taste_profile.rb) · [Generation](../app/services/ratings/taste_profiling/generate_taste_profile.rb) · [Profile publication](../app/models/ratings/taste_profile.rb)

### Readers affected by cutover

| Reader | Preserve or change |
| --- | --- |
| Registry catalogue eligibility and imports | Scope `Film#film_qualities`, `#qualities`, `#has_film_qualities?`, `.without_qualities`, and callers in `LoadFilm`, `LoadFilms`, initial assignment job and service. Keep actual membership predicates distinct from initial admission if an empty current head exists. |
| Registry catalogue and recommendation match | Route `FilmQualityMembership` and `BrowseCatalogue` filtering and preload/order through current rows. Verify `ViewFilmPage`, admin films and quality category displays, and `CalculateRecommendationMatch` candidate membership, including films with no rows. Change the inverse `Registry::Quality#film_qualities` where used to mean current membership. |
| Registry snapshot extraction | Scope every membership count, row aggregate and linked assessment selection in `script/film_knowledge/extract.sql` to current membership in its one-statement snapshot. Use the set’s owner and optional assessment. Preserve SQLite format 1 with null evidence for baselines and verify any extra read permissions before cutover. [Extractor](../script/film_knowledge/extract.sql) · [Snapshot workflow](../script/film_knowledge/README.md) |
| Ratings definition capture | `RatingFilm#accepted_quality_definitions` reads Registry’s current membership, ordered by quality ID. Keep this read contract usable by old Ratings code at the 4B boundary. Capture the precise Registry head when reading live definitions in 4C. An ordinary reassessment using a frozen historical snapshot continues to reference that original basis. |
| Registry admin evidence | Follow the member’s set to the generated assessment and its judgment. Show source attribution and support when available. An observed membership has no inference evidence, even if a legacy link once existed. |
| Ratings current consumers | `RatingQuality.current_rating_qualities_for_user` drives `CountPreferenceEvidence`, `ViewTasteProfile` quality totals, `RecommendationUnlock` and `CalculateRecommendationMatch`. Route it through both current rating and current score set. Preserve any row-based unlock requirement. Reconciliation in `EnqueueRatingQualityReassessments` and `Rating#assessment_policies_outdated?` should use accepted-set presence and applicability. |
| Ratings historical and activity consumers | Replace grouping by assessment ID in `RatingQualityChanges` lateral SQL and `FlowQualityActivity` with grouping by set. Preserve the comparison of a rating’s initial results against earlier rating results available at submission, and before/after-flow comparisons. For legacy groups use the existing assessment `created_at` as the historical comparison clock, retaining its meaning. For new groups use acceptance time. Preserve old observer references by resolving an assessment-only ID to its legacy set or first application during the compatibility window; emit set IDs for new activity. Review `AssessmentJobs`, `ActivityMonitoring`, rating/profile activity presenters and recommendation integration tests. |
| Profile readers | `TasteProfileRevision#summary`, `#incremental_synthesis_basis`, `#synthesis_policy_outdated?`, `ViewTasteProfile`, Home summary, profile inspection, `ReconcileProfilePolicies` and reassessment depend on published state. Expose typed read methods for summary, captured evidence, basis and policy. Verify equivalent published data before retiring embedded formats. The Home and Profile routes and the Ratings evidence judge continue to read published revision text. |

[Catalogue predicate](../app/services/registry/catalogue_queries/film_quality_membership.rb) · [Admin evidence](../app/components/admin/films/association_evidence.rb) · [Rating film](../app/models/ratings/rating_film.rb) · [Current scores](../app/models/ratings/rating_quality.rb) · [Historical score SQL](../app/services/ratings/quality_scoring/rating_quality_changes.rb) · [Activity](../app/services/ratings/quality_scoring/flow_quality_activity.rb) · [Profile revision](../app/models/ratings/taste_profile_revision.rb)

## Proposed quality-set storage and authority

Keep the existing assessment and member models. Add `Registry::FilmQualitySet` and `Ratings::RatingQualitySet`, each owned by its own aggregate. A set is the identity of one whole accepted output. An assessment alone cannot represent a mixed historical film or distinguish two score sets calculated from one assessment under different weights.

| Relationship | Proposed storage and constraints |
| --- | --- |
| Aggregate to sets | `film_quality_sets.film_id` and `rating_quality_sets.rating_id` required. Unique `(id, owner_id)` targets for composite FKs. Index each `(owner_id, id)` for history. Registry keeps restrictive catalogue access, Ratings follows rating deletion. |
| Set to assessment | Registry requires a same-film assessment for generated sets and prohibits one for all observed sets. Ratings should capture the scoring origin once per set, subject to the evidence review below. |
| Set to members | Use required set and quality FKs and unique `(set_id, quality_id)`. Registry removes both direct owner and provenance keys after verification. Ratings should derive both through the set wherever the source constraint permits. Verify complete immutable membership before the head changes. |
| Aggregate to current set | Nullable `films.current_film_quality_set_id` and `ratings.current_rating_quality_set_id` with composite same-owner FKs. A single pointer is the current authority. A NULL head with saved assessments is unapplied. A head with no members is accepted empty. Earlier accepted sets remain readable through history. Current Ratings reads also require the latest rating revision. For private cascades use non-restricting, transaction-safe head referential semantics and test a complete owner delete/restore replay including the FK cycle. |
| Set lineage | Generated sets carry acceptance time and business policy version. Registry observations carry only `baseline_observed_at`. Preserve Ratings group order and comparison clock independently of any decision to retain original assessments. Never invent dates, versions or provenance. |

Only create sets in the acceptance transaction, except for observed legacy groups during cutover. Capture expected head on entry, resolve dependencies out of transaction, then recheck the owner, expected head, applicable versions, freshness and completeness under the owning lock. Return an existing equivalent head for safe workflow re-entry with the same dependencies and business version. For quality sets, reject an incompatible intervening head against the captured acceptance context. Profile uses the evidence and policy coverage rules below. Keep the Registry operator action’s explicit already-assigned outcome. A return to an earlier result after a distinct accepted head requires an eligible new acceptance and a fresh set identity. Avoid permanent uniqueness by assessment and policy that would prohibit that history. Rating and Registry empty results continue to follow current admission. The model storage can represent an empty accepted head, while Registry initial zero matches remain unapplied and Ratings keeps the no-qualities no-op.

**Illustrative rows.** Legacy film 40 has quality 2 from assessment 81 and a manual quality 7. Baseline set 19 has both original member rows, no retained assessment at either level and an observation time. Its head is 19. A future domain-level replacement of 19 with set 20 atomically retains both histories. Under this increment only tests exercise replacement. Rating 90 has scores from assessment 51 at scoring v1 in set 200. Scoring v2 can accept set 201 referencing the same 51 with different scores. Current readers see 201 and historical activity can still read 200. A persisted assessment 52 after a failed application has no set or authority.

[Registry constraints](../db/migrate/20261029130000_create_film_quality_catalogue.rb) · [Ratings member constraints](../db/migrate/20261107110000_create_rating_qualities.rb) · [Ratings assessment FK](../db/migrate/20261107120000_create_rating_quality_evals.rb) · [Score-source trigger and constraint](../db/migrate/20261204123000_add_score_source_to_rating_qualities.rb) · [Assessment renames and trigger update](../db/migrate/20261216170000_rename_ai_assessment_storage.rb)

## Explicit orchestration

These sequence diagrams show calls made for an admitted request. Return arrows pass domain data or persisted artefacts. Each commit shown is independent unless enclosed in an acceptance boundary. Catalogue, Profile and score reads use the authoritative records directly.

### Registry film quality attribution

#### Architectural layers

Solid arrows show explicit calls. Dotted arrows show which evidence or artefact a result depends on. The orchestrator supplies the resolved inputs at each call.

```mermaid
flowchart TB
  O[AssignInitialFilmQualities]
  subgraph Evidence
    E[Film source and CaptureQualityVocabulary]
  end
  subgraph Inference
    I[ObtainFilmQualityJudgment] --> J[FilmQualityJudge on a miss]
    G[(FilmQualityJudgment)]
  end
  subgraph Interpretation
    A[AssessInitialFilmQualities]
    P[(FilmQualityAssessment)]
  end
  subgraph Business
    B[AcceptInitialFilmQualities] --> F[Film mutation]
    S[(FilmQualitySet and members)]
  end
  O --> E
  O --> I
  O --> A
  O --> B
  B -->|locked refresh| E
  G -.-> E
  P -.-> G
  P -.-> E
  S -.->|generated sets only| P
```

#### Service interaction

```mermaid
sequenceDiagram
    participant Entry as Job or synchronous caller
    participant Assign as AssignInitialFilmQualities
    participant Vocabulary as CaptureQualityVocabulary
    participant Judging as ObtainFilmQualityJudgment
    participant Judge as FilmQualityJudge
    participant Assess as AssessInitialFilmQualities
    participant Accept as AcceptInitialFilmQualities
    participant Film
    Entry->>Assign: Film ID
    Assign->>Film: Check initial eligibility and capture source and head
    Assign->>Vocabulary: Read ordered definitions and categories
    Vocabulary-->>Assign: Vocabulary snapshot
    Assign->>Judging: Film, source, definitions and context
    Note over Judging: Look up oldest compatible judgment
    opt Judgment miss
        Judging->>Judge: State and rendered questions outside write locks
        Judge-->>Judging: Native result
        Note over Judging: Validate, lock, recheck winner and commit judgment
    end
    Judging-->>Assign: FilmQualityJudgment
    Assign->>Assess: Judgment, source, definitions and categories
    Note over Assess: Check applicability and selection compatibility
    opt Assessment miss
        Note over Assess: Rank, apply threshold and caps, lock, recheck and commit selection
    end
    Assess-->>Assign: FilmQualityAssessment
    Assign->>Accept: Film, assessment, expected head and acceptance version
    Note over Accept: Lock film and both vocabulary tables
    Accept->>Vocabulary: Read live vocabulary under lock
    Vocabulary-->>Accept: Current definitions and categories
    Note over Accept: Check freshness and policies
    alt Equivalent in-flight winner
        Accept-->>Assign: Verified current set
    else Initial state still eligible
        Accept->>Film: Apply selected membership
        Film-->>Accept: Set with members and pointer, or no set for zero matches
        Note over Accept: Commit whole change atomically
        Accept-->>Assign: Accepted set or nil
    end
    Assign-->>Entry: Film, assessment, set and current members
```

#### Execution and recovery

The job path records technical failures in GoodJob. A synchronous operator gets the domain outcome or exception directly. Arrows below show workflow order and outcomes.

```mermaid
flowchart TD
  Trigger[Discovery or authorised scheduling] --> Job[One film per GoodJob execution]
  Job --> O[Public assignment capability]
  Direct[Explicit synchronous caller] --> O
  O --> Gate{Initial assignment eligible?}
  Gate -->|Missing or already assigned| Stop[Job records removed or already assigned]
  Gate -->|Other admission error| Error[Report failure to caller or GoodJob]
  Gate -->|Yes| E[Capture source and vocabulary]
  E --> G{Compatible judgment?}
  G -->|No| I[Infer, validate and commit or take winner]
  I --> A{Compatible assessment?}
  G -->|Yes| A
  A -->|No| D[Select and commit or take winner]
  D --> L[Lock and recheck live state]
  A -->|Yes| L
  L -->|Stale or intervening change| Sup[Superseded or already assigned, no write]
  L -->|Equivalent winner| Done[Return current set]
  L -->|Zero selected| Zero[Completed assessment, warning and no set]
  L -->|Eligible selection| Write[Commit complete set, members and pointer]
  Write --> Done
  I -->|Failure| Error
  D -->|Failure| Error
  Write -->|Rollback| Error
  Error -.->|Only on authorised retry| Job
```

Only explicitly admitted retries return to the orchestrator. A committed judgment survives selection failure. A committed assessment survives a rejected or failed publication. No persistence event schedules work, and an uncommitted provider call can be repeated.

#### Persistence relationships

```mermaid
erDiagram
    Film ||--o{ FilmQualityJudgment : owns
    FilmQualityJudgment ||--o{ FilmQualityAssessment : informs
    Film ||--o{ FilmQualityAssessment : "same-film constraint"
    Film ||--o{ FilmQualitySet : owns
    Film o|--o| FilmQualitySet : "points to current"
    FilmQualityAssessment o|--o{ FilmQualitySet : "required for generated sets"
    FilmQualitySet ||--o{ FilmQuality : contains
    Quality ||--o{ FilmQuality : identifies
    Film {
        bigint id PK
        bigint current_film_quality_set_id FK
    }
    FilmQualityJudgment {
        bigint id PK
        bigint film_id FK
        string inference_policy_version
        string model
        jsonb input
        jsonb support
        jsonb provenance
    }
    FilmQualityAssessment {
        bigint id PK
        bigint film_id FK
        bigint film_quality_judgment_id FK
        string selection_policy_version
        jsonb output
    }
    FilmQualitySet {
        bigint id PK
        bigint film_id FK
        bigint film_quality_assessment_id FK
        datetime baseline_observed_at
        datetime accepted_at
        string acceptance_policy_version
    }
    FilmQuality {
        bigint id PK
        bigint film_quality_set_id FK
        bigint quality_id FK
    }
```

The optional pointer is the sole current authority. A set may be empty. Only observed sets lack an assessment. The [two migration gates](operations/registry_attribution_cutover.md) preserve existing member IDs and remove the obsolete per-member provenance after verification.

### Ratings quality scoring

```mermaid
sequenceDiagram
    participant Job as Initial or reassessment job
    participant Score as ScoreRatingQualities
    participant Assess as AssessRatingQualities
    participant Journal as CheckJournalEvidence
    participant Profile as CheckProfileEvidence
    participant Accept as AcceptRatingQualityScores
    Job->>Score: rating ID
    Note over Score: Admit current rating and capture definition basis and current published Profile
    Score->>Assess: rating, definition basis, published Profile and composition policy
    opt Journal present and applicable questions
        Assess->>Journal: rating notes, reaction and journal question scope
        Journal-->>Assess: compatible or newly committed journal batch
    end
    Note over Assess: Interpret journal evidence and establish unresolved eligible qualities
    opt Published Profile and eligible unresolved qualities
        Assess->>Profile: lineage, published revision, reaction and eligible definition groups
        Profile-->>Assess: compatible or newly committed judgment coverage with batch origins
    end
    Assess-->>Score: committed RatingQualityAssessment with determinations and origins
    Score->>Accept: assessment, captured acceptance inputs and scoring policy
    Note over Accept: Verify current rating, head, policy, chronology and definition basis
    Note over Accept: Rating writes score set, members and current pointer atomically
    Accept-->>Score: RatingQualitySet
    Score-->>Job: Accepted set or existing domain outcome
```

The Profile reassessment job uses its existing revision argument to locate and acknowledge the durable request. Scoring captures the current published revision for the individual rating, then supplies that captured revision to assessment. An already running ordinary assessment can still accept an earlier captured revision under the existing chronology rules. Each evidence check calls its existing native Judge if it lacks compatible coverage. No applicable definition coverage ends the workflow before assessment or acceptance. Assessment owns the conditional branch and can reuse a persisted combined result once it has resolved its actual dependencies.

### Glutton Profile refresh

```mermaid
sequenceDiagram
    participant Job as RefreshTasteProfileJob
    participant Refresh as RefreshTasteProfile
    participant Evidence as JournalEvidence
    participant Synthesize as SynthesizeTasteProfile
    participant Specialist as TasteProfileSpecialist
    participant Validate as ValidateTasteProfileSynthesis
    participant Publish as PublishTasteProfile
    Job->>Refresh: authorised user ID
    Refresh->>Evidence: active owner and published evidence basis
    Evidence-->>Refresh: captured journals, comparison and citation mapping
    Note over Refresh: Keep ordinary no-ops and continue for applicable policy work
    opt Sufficient journals
        Refresh->>Synthesize: journal evidence and contextual previous revision
        opt No compatible inference
            Synthesize->>Specialist: first, rebuild or incremental request
            Specialist-->>Synthesize: structured specialist result
            Note over Synthesize: Validate response contract and commit inference
        end
        Synthesize-->>Refresh: TasteProfileInference
    end
    Refresh->>Validate: inference or deterministic clearing input, citation evidence
    Validate-->>Refresh: committed TasteProfileSynthesis
    Refresh->>Publish: validated synthesis and captured publication inputs
    Note over Publish: Under active-owner lock recheck current evidence, policies and head
    alt Current revision already covers the compatible synthesis
        Note over Publish: Keep current revision and original provenance
    else Eligible replacement or first publication
        Note over Publish: Atomically publish revision, mark request and enqueue reassessment
    end
    Publish-->>Refresh: TasteProfileRevision
    Refresh-->>Job: Published revision or valid no-op
    Note over Job: Acknowledge a captured request generation only on valid completion
```

### Capability layout and names

Keep the existing public constants and their Zeitwerk paths. Each paired directory is a namespace under its public class. For example, `registry/quality_management/assign_initial_film_qualities/film_quality_judge.rb` defines `Registry::QualityManagement::AssignInitialFilmQualities::FilmQualityJudge`. Define the paired file as a class and keep the acronym inflections, model and job paths, and domain error namespaces unchanged. Audit real callers and policy assets when moving code. A job, task or diagnostic that intentionally exercises a lower-level contract should use the domain's named entry point for that purpose. Reconciliation uses read-only admission queries and the public job, not a private specialist.

```text
app/services/
  registry/quality_management/
    assign_initial_film_qualities.rb
    assign_initial_film_qualities/
      capture_quality_vocabulary.rb
      obtain_film_quality_judgment.rb
      film_quality_judge.rb
      assess_initial_film_qualities.rb
      accept_initial_film_qualities.rb
  ratings/quality_scoring/
    score_rating_qualities.rb
    score_rating_qualities/
      assess_rating_qualities.rb
      check_journal_evidence.rb
      journal_evidence_judge.rb
      check_profile_evidence.rb
      profile_evidence_judge.rb
      interpret_quality_evidence.rb
      accept_rating_quality_scores.rb
  ratings/taste_profiling/
    refresh_taste_profile.rb
    refresh_taste_profile/
      journal_evidence.rb
      note_comparison.rb
      synthesize_taste_profile.rb
      taste_profile_specialist.rb
      validate_taste_profile_synthesis.rb
      publish_taste_profile.rb
```

Version the effective policy independently of its representation. Keep small policies in Ruby and colocate longer prompt or schema files when they improve readability. Judges and Agents own native configuration, specialists own instructions and schemas, interpretation operations own deterministic rules, and models own mutable vocabulary. Registry v1 moved to the Judge without changing the wire contract. Only selection owns the threshold. Preserve older recorded policies verbatim. Keep `Ratings::RatingQualityScores` in its existing model role for the rating’s calculation. Published readers, activity readers, job admission and reconciliation stay in their current capability areas. `GenerateTasteProfile` is split because its model request and deterministic processing now have independent persistence. Use `TasteProfileInference` for the complete, technically valid specialist result, `TasteProfileSynthesis` for its deterministically validated and processed interpretation, and `TasteProfileRevision` for authoritative publication.

No current peer capabilities justify a shared directory in these layouts. If future Registry reattribution uses initial attribution’s Judge or selection, a `QualityManagement::Shared` directory is appropriate only if attribution and reattribution are peer capabilities. If one naturally specialises the other, keep the shared operations with the encompassing capability. Leave any reattribution decisions to its own work. Foundation continues to own configuration and telemetry.

## Compatibility and production ownership

A released version is immutable within its owning policy. Maintain existing inference numbers for identical effective contracts and start separately owned deterministic policies at v1 with unchanged rules. A model, question, schema, effective request setting or rendering rule change that alters the inference contract advances its inference version. A deterministic interpretation or acceptance change advances the policy producing its output. Changes to data, such as a category cap value, may change an input snapshot without a software policy release. A reversion gets a higher version. Release tests compare effective contracts to fixtures, including code-configured settings. Full policy-content comparisons can leave new-record lookups only after deployed writers record authoritative versions and effective contracts. Exact input, model and question comparison still applies where those fields are relevant to the result.

| Artefact and owner | Compatibility and coverage | Active policy mapping |
| --- | --- | --- |
| Registry judgment, `ObtainFilmQualityJudgment` with the existing Judge | Same film, scoped source/revision evidence and title, exact rendered questions, definition IDs and inference-relevant values, complete coverage and expected model. Ignore category name/caps/weights unless they change the effective request. Recheck full captured film source and vocabulary at acceptance, including membership phantoms. | `FilmQualityJudge` inference v1, Jev 1.14.0, evidence policy, state/criteria templates, native probability contract and existing 512 KiB admission limit. |
| Registry assessment, `AssessInitialFilmQualities` | Exact judgment ID, category membership and captured relevant definitions/categories, selection version and source freshness snapshot. Derive selected IDs from ranked decisions and retain distinct freshness inputs. Cap-only change resolves the same judgment first and recomputes selection. | Selection v1, inclusive 0.60, support descending with ID tie-break, category cap. Weights remain outside membership. Registry owns the separate initial application eligibility. |
| Ratings journal judgment, `CheckJournalEvidence` | Same rating revision, exact note/evidence state, rendered reaction and question IDs, required definitions and complete coverage under the active model/policy. Journal wire IDs include rating ID. Keep exact IDs and run the journal check when a resubmission has changed notes, including when profile evidence remains compatible. | `JournalEvidenceJudge` inference v2, Jev 1.14.0, state/templates, definition and reaction rendering, 560-pair cap and complete native result contract. |
| Ratings profile evidence judgment, `CheckProfileEvidence` | Same rating film lineage and owner, exact published profile revision ID, expected reaction and model, exact question ID and definition/rendered content. For each eligible quality require its complete applicable question group. A different published revision is a different dependency even with identical text. Reuse across rating revisions is safe with this key and retained origins. | `ProfileEvidenceJudge` inference v1, Jev 1.14.0, state/templates and native result contract. |
| Ratings combined assessment, `AssessRatingQualities` | Exact rating revision, definition basis and captured values, profile revision or absence, full per-question batch references and composition version. Record journal precedence, eligibility and determinations, including distinct states for skipped, no applicable evidence and validated negative results. Profile chronological coverage of an accepted score set is an admission rule, not a substitute for exact profile evidence identity. | Composition v1, journal/profile 0.80 support and 0.60 competition, preference ordering, journal execution fallback and profile eligibility under `InterpretQualityEvidence` and the evidence checks. Keep existing reaction mapping separate from score magnitudes. |
| Ratings accepted score set, `Rating#apply_quality_assessment!` and `RatingQualityScores` | Exact compatible assessment and scoring version under expected head/latest rating and freshness checks. A scoring-only change needs no new judgment or assessment when those dependencies remain compatible. | Scoring v1, baselines 2/1/−1/−2, explicit ±5 with exception and ruled-out rules, praised execution 3, criticised execution 0, profile reinforcement ±3 or 0. Keep existing score-source and classification semantics. |
| Profile inference, `SynthesizeTasteProfile` with `TasteProfileSpecialist` | Same owner, inference version, current relevant journal evidence and required model/effective inference contract. Compare evidence by film, note content and relevant film context. Rating IDs and prior published revision IDs describe exact production provenance. | Specialist inference v2, `gpt-6.1-terra`, Responses, low effort, 3,200 output tokens, 4,000,000-byte limit, existing prompt/schema, deferred binding, disabled truncation and `store: false`. A changed inference policy rebuilds without prior conclusions. |
| Validated Profile synthesis, `ValidateTasteProfileSynthesis` | Exact inference where present, processing version and equivalent relevant citation evidence. Identical journal content under a superseding rating ID preserves compatible citation output and its original provenance. A deterministic clearing synthesis uses its captured evidence and clearing case. | Processing v1, two-film minimum, narrative/summary limits (6,000/500), ordered unique anchors, allowed note IDs, unique quotes and character offsets, film diversity and retained quote mapping. |
| Published Profile revision, `PublishTasteProfile` and `TasteProfile#publish_revision!` | Validated synthesis, applicable active policy versions and live evidence, sufficient accepted coverage and no duplicate or regression. | Existing publication semantics and same-owner request/job effect. Split a business policy version when an independently changing acceptance rule affects accepted outcomes. |

[Registry policy](../app/services/registry/quality_management/assign_initial_film_qualities/film_quality_judge.rb) · [Journal policy](../app/services/ratings/quality_scoring/check_journal_evidence_v2.json) · [Profile evidence policy](../app/services/ratings/quality_scoring/check_profile_evidence_v1.json) · [Interpretation](../app/services/ratings/quality_scoring/interpret_quality_evidence.rb) · [Scoring](../app/models/ratings/rating_quality_scores.rb) · [Profile specialist](../app/services/ratings/taste_profiling/taste_profile_specialist.rb)

### Service and artefact contracts

Only the producer validates its result before committing it. This applies to every workload, including future Film Analysis. Consumers check applicability, ownership, freshness and local integrity. They trust committed inputs without revalidating them or replaying deterministic policy. Fail explicitly on a contract violation. Never fill gaps, coerce or clamp malformed answers.

Inputs below describe the proposed operation boundaries. Scope and policy are domain inputs, and an operation can get its own active policy from its existing configuration. Loading compatible artefacts is local to their producers. Native specialists receive rendered inputs and return typed results to the owning inference operations. They own interaction and technical response behavior, with no writes of their own.

| Operation and caller | Supplied inputs and owning policy | State, compatibility, validation and result |
| --- | --- | --- |
| Registry `AssignInitialFilmQualities.call(film_id:)` from imports, job or operator | Source eligibility, initial-only admission and execution context. Ask Film for its source and `CaptureQualityVocabulary` for ordered definitions and categories. | Reads current film/set/membership and vocabulary. Coordinates three operations and returns the accepted set or established domain outcome. Adapt existing import, job and console result handling together, preserving their film, assessment, member and warning semantics. An unapplied zero-match assessment remains available to the caller. Evidence is a scoped snapshot, with durable provenance on the judgment and assessment. |
| `CaptureQualityVocabulary` from assignment and acceptance | Read ordered definitions, names, category membership and ceilings. Reject empty or incomplete vocabulary. | Project authoritative data without persistence. Acceptance repeats the read under SHARE locks protecting vocabulary membership. |
| `ObtainFilmQualityJudgment` from assignment | Film, scoped source evidence, inference definitions and operation context. Owns compatibility with the Judge’s configured inference contract. | Exact relevant source and title, rendered question IDs/content, model, policy, film and complete coverage. Technical validation precedes an independent insert of `FilmQualityJudgment`. Existing `FilmQualityJudge` produces the typed probabilities. |
| `AssessInitialFilmQualities` from assignment | Resolved judgment and category/definition snapshot. Owns deterministic selection. | Match judgment identity, selection version and relevant selection and freshness inputs. Derive IDs, ranks and reasons once from the trusted probabilities. Persist and return `FilmQualityAssessment` independently. |
| `AcceptInitialFilmQualities` from assignment | Film, assessment, expected head and acceptance version. Owns acceptance eligibility and transaction coordination. | Re-read source, vocabulary, applicable versions and current membership under lock. The film model enforces initial-only mutation. Write `FilmQualitySet`, members and head together when selection is nonempty. Zero matches leave the assessment unapplied. Duplicate operator assignment has the existing explicit failure. |
| Ratings `ScoreRatingQualities.call` from initial and reassessment jobs | Rating ID and execution context. Owns admission, live versus frozen definition selection and per-rating coordination. Resolve active policy applicability from accepted coverage using the existing job arguments. | Reads current rating, current set, Registry definitions or frozen basis and applicable published revision. Returns the accepted set or domain outcome without a separate orchestration record. |
| `CheckJournalEvidence` from assessment | Rating revision, notes, reaction and applicable rendered question scope. Owns journal judgment compatibility. | Same rating and exact rendered evidence/model/questions and inference version. Require complete contract coverage. Native `JournalEvidenceJudge` fills missing judgment work. Independently returns a persisted journal `RatingEvidenceJudgment`. |
| `CheckProfileEvidence` from assessment | Rating film lineage, published Profile revision, reaction and eligible definition groups. Owns profile judgment compatibility. | Same owner and lineage, exact published revision, rendered inputs/model/questions and inference version. Return complete per-quality groups with batch origins. Native `ProfileEvidenceJudge` answers missing groups and each new batch commits independently as a profile `RatingEvidenceJudgment`. |
| `AssessRatingQualities` from scoring | Rating, captured definition basis, optional published revision and composition policy. Owns journal precedence, profile eligibility and composition. | Resolve journal first where applicable, interpret it, then pass unresolved eligible groups to the profile check. Match exact dependencies including relevant skipped/absent evidence, frozen or live definition basis and composition version. Validate coverage and lineage, then persist and return `RatingQualityAssessment` independently. |
| `AcceptRatingQualityScores` from scoring | Assessment, captured head/chronology/definition basis and scoring policy. Owns score-set acceptance. | Recheck active owner, latest rating, current head, chronological coverage, applicable versions and live or frozen basis. The rating model enforces mutation and uses `RatingQualityScores` for member calculation. Write `RatingQualitySet`, scores and head together. Compatible re-entry can return the current set. |
| Profile `RefreshTasteProfile.call` from refresh job | Authorised user ID and execution context. Owns workflow admission and coordinates evidence, inference, processing and publication. The job retains its manual authorisation and evidence-request handling. Check applicable policies without requiring a new job payload. | Reads published revision and pending evidence state. Acknowledgement remains at the existing job/request boundary after successful publication or a valid no-op. Return `TasteProfileRevision` when present. |
| `JournalEvidence` from refresh and publication | Active owner, and prior captured notes when a comparison is needed. Owns journal selection, evidence equivalence and freshness projections. | Query current noted ratings plus film context. Return exact evidence, substantive comparison and retained-note mapping using `NoteComparison`. Join evidence under the existing owner/transaction rules. Persist evidence provenance on consuming results, with no separate evidence table. |
| `SynthesizeTasteProfile` from refresh | Owner and journal evidence. Previous published revision is contextual for production on a miss, along with inference context. | Resolve a compatible `TasteProfileInference` by evidence, owner and inference policy. The existing native Agent supplies the complete model result on a miss. Validate the response contract, independently persist the inference with exact production evidence and incremental basis, and return it. |
| `ValidateTasteProfileSynthesis` from refresh | Inference or explicit deterministic clearing case, supplied citation evidence and processing policy. | Match the exact inference, processing version and relevant citation evidence by equivalence, or clearing evidence and policy. Preserve a compatible synthesis and its original citations when only rating IDs change. Apply narrative, summary, quote and annotation rules. Independently persist and return the validated `TasteProfileSynthesis`. |
| `PublishTasteProfile` from refresh | Validated synthesis, captured publication context and applicable policy versions. | Recheck owner, live evidence, policy and latest accepted coverage under lock. Use the Profile model to publish immutable `TasteProfileRevision`, with request and enqueue in the same transaction. Replay returns an existing equivalent revision without enqueueing again. |

### Judgment and assessment records

- **Registry judgment.** Search by film, inference version and model, then compare exact inputs in ID order. The oldest compatible batch wins. A short film lock serialises the second lookup and insert after inference. Save model, version and support once. Store source identity, exact state and questions, and the ordered inference definitions. Definition text overlaps rendered criteria so compatibility, vocabulary checks and export can read structured fields without parsing prompts. State holds the paragraphs once. Provenance adds the other Wikipedia attribution and licence fields, call correlation, timing, size limit and usage. GoodJob owns technical failures.
- **Registry assessment.** Require the immutable judgment. Retain `film_id` for composite foreign keys from assessment to judgment and set to assessment. This enforces one film across the chain without a trigger. Index candidates by judgment, selection version and ID. Persist one threshold, category snapshot and ranked decisions with quality, category and reason. Require integer quality and category IDs, positive integer ranks and one of `selected`, `category_ceiling` or `below_threshold` before persistence. Derive selected IDs from reasons and read support through the judgment. TMDB metadata freezes the remaining freshness input. Only changed Wikipedia metadata needs an override when selection reuses a judgment. No request placeholder, complete-status flag, copied probabilities, policy object or response archive. Acceptance time and policy belong to each generated set. Its members materialise the authoritative catalogue for indexed reads, including observed membership without upstream work.
- **Ratings.** Use one immutable `RatingEvidenceJudgment` table with a checked journal/profile discriminator because both are validated probability batches with the same storage responsibility. Reference the origin rating and its rating film with a same-lineage composite FK, and the published Profile revision for profile kind. Index journal lookups by origin rating/kind/version and profile lookups by rating film/revision/kind/version. Store exact question IDs, rendered scope and normalized result map, native model and original correlation. The origin rating is an immutable source for journal text. The revision is the source for profile text. Protect any necessary mutable definition snapshot with the originating questions. Check kind-specific fields, total coverage, finite probabilities, lineage and owner. Persist batches after each successful call under short owner/lineage checks. No separate answer table is needed for the bounded batches. For each compatible quality group, take all required answers from the oldest compatible batch containing that complete group. Resolve only missing groups. Store a stable question-to-batch mapping with the original result IDs in the combined assessment. Validate every reference against same-lineage batches, and use scalar FKs for journal batch and profile revision. Profile dependencies can use a normalized join if measured access or deletion requires one. Start with an immutable JSON map validated at write time with no independent batch deletion; all maps and batches share the same deletion root. Add `(rating_id, composition_policy_version, id)` for assessment candidates and compare exact dependency map and definition basis under the short write lock.
- **Historical admission.** Preserve accepted coverage against the frozen cutover rules where provable. Keep unknowns explicit. Missing batches or versions alone never enqueue work. Do not manufacture provenance or convert embedded answers. A later eligible operation can pay the cost of fresh inference. Registry retires its old evidence after verification. Ratings and Profile need their own decisions below.

Example: journal batch 11 commits, then profile fails. Retry reuses 11. Profile batch 12 covers quality A, and a later journal revision leaves A and B unresolved. The new journal gets its own batch with the new rating ID. If the same published profile and reaction apply, reuse A from 12 and request B alone. The new assessment records A’s origin 12 and B’s distinct batch. A composition failure can repeat from both committed dependencies. No assessment-based response extraction is needed for new shapes. When a new Profile revision arrives, reuse compatible journal data and resolve profile coverage for the new revision only.

### Profile inference, synthesis and publication

**Capture and compare.** Move the existing current-rating evidence query and projections from `RefreshTasteProfile` into its scoped `JournalEvidence` operation. Reuse `NoteComparison` for per-film text comparison and retained-note mapping. Ordinary journal admission still compares note text by film. On admitted work, compare by film, exact note text and relevant context (title, source evidence and source revision). Exclude rating IDs and release dates from this semantic comparison and retain the exact IDs in provenance. Preserve the distinct publication freshness check against live evidence, including source context. A context-only change remains an ordinary no-op before admission, while a material context change during admitted work can make its evidence stale.

**Resolve the inference.** Add immutable `Ratings::TasteProfileInference` in `taste_profile_inferences` with a same-profile FK and optional same-profile basis revision FK. Index candidates by `(taste_profile_id, inference_policy_version, id)`. Use a unique `(taste_profile_id, id)` target on inferences and revisions for composite links as needed. Prefer the published revision’s linked inference when compatible, then choose a stable compatible candidate from the owner’s history. A new inference stores one complete, technically valid model result (narrative, summary, conclusions and quotes), the exact evidence IDs, source snapshots, prior revision and incremental manifest, plus provider, model and usage provenance where known. The basis revision records what the specialist saw and its identity does not affect reuse.

On a miss, use the published Profile as a proxy for already processed journal evidence. Keep the incremental request bounded by carrying forward eligible conclusions and supplying changed notes and uncited retained notes as today. Map retained quotes to eligible evidence using existing rules. A changed inference policy rebuilds without the previous conclusions. Alternative strategies that independently interpret journals or periodically reconstruct from original notes remain deferred. Re-read the owner and verify the same-profile basis under the short insert lock.

**Validate and process.** Keep `Ratings::TasteProfileSynthesis` as an immutable validated result with a same-profile `taste_profile_inference_id`, processing version, actual citation evidence manifest or immutable references, processed summary and annotation projections. Reuse requires the exact inference, active processing policy and equivalent relevant citation evidence whose original references remain valid. Prefer the synthesis behind the published revision when compatible. Changing a rating ID alone leaves the original synthesis, evidence IDs and citation offsets intact. When changed evidence or processing policy requires production, validate citable IDs against the inference’s original eligible universe and resolve supplied citation evidence using the existing rules. A remapped citation must identify an eligible same-owner rating for the same film and uniquely locate its quote, with recomputed offsets. A clearing synthesis uses captured evidence and empty projections without an inference link. A generated no-pattern result retains its inference. Preserve the published projection and unique revision-to-synthesis relationship. Resolve historical dependencies before changing storage.

**Equivalent-journal replay.** Rating #101 contains a journal for The Descent. Inference #31 incorporated it, synthesis #51 validated it, and revision #11 published that synthesis. Rating #102 replaces #101 with identical journal content and all relevant evidence and applicable policies stay compatible. Ordinary refresh admission can return a no-op. If a refresh is explicitly admitted, `SynthesizeTasteProfile` resolves #31, `ValidateTasteProfileSynthesis` resolves #51, and `PublishTasteProfile` returns #11. Both paths make zero model requests and add no inference, synthesis, revision, or Profile-driven rating quality reassessment. The published citation keeps its #101 provenance. The orchestrator supplies evidence and receives producer results. The new rating’s own independent scoring job retains its existing contract.

**Accept.** `PublishTasteProfile` receives the validated synthesis and the captured publication context, including applied layer versions and exact evidence provenance. Under the existing active owner lock, re-read the Profile head and fresh evidence through `JournalEvidence`. Check the supplied synthesis scope, applicable active versions and the publication projection against live evidence. Upstream services own reusable-result compatibility and quote processing. Publication checks their committed result and accepted coverage rather than performing those algorithms again.

If the current revision already publishes the same synthesis or an equivalent accepted result, return it on workflow replay and skip reassessment enqueue. If an intervening accepted revision covers the same currently required evidence and active policies with a different result, treat conflicting work as superseded. Accept an advancing candidate if it remains eligible for the live evidence and applicable policies and the intervening head lacks that coverage. A stale policy, changed relevant evidence or superseded candidate fails using the owning domain outcome. Keep the unique synthesis constraint and owner/model locks. Neither a changed head ID by itself nor newer inference activity decides freshness. The original basis revision remains part of the inference’s provenance. Existing historical revisions cannot be relabelled or republished to recreate an old acceptance.

For example, inference 31 uses revision 10 as context after a journal changes. Validation under processing v1 produces synthesis 50, published as revision 11. An authorised refresh under processing v2 can reuse inference 31, validate it into synthesis 51, and publish revision 12. Revision 11 becoming current changes which basis would be supplied on a future inference miss. It leaves inference 31 compatible. If enqueue fails, the revision and request roll back together while 31 and 51 remain reusable. A valid inference whose result fails citation validation remains available for an eligible correction without an automatic retry loop.

[Note comparison](../app/services/ratings/taste_profiling/note_comparison.rb) · [Synthesis validation](../app/models/ratings/taste_profile_synthesis.rb) · [Profile constraints](../db/migrate/20261108110000_create_taste_profiles.rb) · [Empty result constraint](../db/migrate/20261204100000_allow_insufficient_taste_profile_evidence.rb) · [Refresh behaviour tests](../test/services/ratings/taste_profiling/refresh_taste_profile_test.rb)

## Transactions, concurrency and account lifecycle

There is no write transaction around model I/O. Provider success before a failed result insert can require another call. For parallel production, preserve the existing GoodJob and Ratings advisory controls, and use short owner-locked compare/insert at the artefact boundary so equivalent finishers converge on one stored winner. No exactly-once provider guarantee. Reject incompatible or stale publications under the owning lock without losing prior accepted history. A genuine duplicate publication observes the already-accepted synthesis and does not enqueue again. Caller-visible supersession still uses the existing owning failure where applicable.

Ratings acceptance retains latest rating and chronological Profile coverage checks, including preventing a late earlier profile result from overwriting a set that already covers a later revision. Keep ordinary coverage admission distinct from existing policy reconciliation, which requires the current Profile head and live definitions. A business-only change can reuse the assessment when those resolved dependencies are still compatible. If live definitions or Profile coverage also changed, resolve just the newly required work. On new definition capture, verify exact Registry head and mutable definitions before accepting. For a routine carry-forward of frozen definitions, verify the accepted predecessor and declared frozen basis rather than substituting today’s catalogue. Re-read the owner, rating film and assessment under publication locks. Follow production submission lock order and prove with separate sessions. Recheck live-catalogue facts in a short consistent lock window, using Registry’s film/vocabulary lock ordering if those mutable inputs are required. No cross-domain writes. See [application transaction guidance](architecture_brief.md#transactions-locks-and-freshness).

Private batches, unaccepted assessments, sets, inferences and syntheses must cascade through rating film/rating or taste profile to the active identity. Both ordinary deletion and `ReplayAccountDeletions` call the owning destruction path. Prove head FKs, same-owner dependency links and unpublished artefacts do not block deletion. Owner removal while inference runs must prevent insert; lock/re-read and enforce FKs rather than trusting a loaded record. Test account deletion and replay after migrations against a restored representative snapshot, with another account’s data intact. Registry retains its catalogue restrictions and Wikipedia provenance/licensing. Never expose private payloads in errors, traces, GoodJob arguments or new public/admin paths. Use existing authorized readers and intent-oriented `ActivityMonitoring`. Count native inference on actual dispatch only. [Replay](../app/services/identity/account_administration/replay_account_deletions.rb) · [Identity destruction](../app/models/identity/user.rb) · [Reassessment delivery](../app/jobs/ratings/reassess_rating_qualities_job.rb)

## Business ownership and authoritative reads

Business entities provide stable ownership for artefacts produced on their behalf. Exact upstream links preserve lineage even when one inference contributes to multiple syntheses and publications, or one assessment supports score sets under multiple business policies. Registry’s film anchors its judgments, assessments and accepted sets. Ratings’ rating and rating-film lineage anchor its evidence, assessments and score sets. Film Analysis applies the same principle to its film or cut and records exact approved versions for accepted knowledge and publications. Each domain owns its relational structure.

The viewer’s `TasteProfile` owns its inferences, syntheses and revisions. Establish that identity to persist useful first inference work. If processing fails, retain the parent and inference. An eligible later execution can resolve that inference, persist the synthesis and publish the first revision. Ensure the Home, Profile and Ratings readers determine availability from the authoritative revision. An initially empty, unchanged Profile creates no records. Same-owner foreign keys protect lineage, and owner deletion and restore replay cover published and unpublished artefacts. An existing accepted revision stays authoritative until a replacement goes through publication. The existing parent and revision association express this lifecycle without a staging entity, execution parent or extra state.

## Work management and recovery

The [work management specification](ai_artefact_implementation_plan.md#35-work-management-and-recovery) distinguishes five responsibilities. Domain requests record outstanding obligations where needed. GoodJob schedules work and tracks its attempts. Default to one job per independently retryable operation, including work admitted in bulk. A technical failure fails that job. Domain requests retain their own completion and supersession rules. Producers own compatibility and persistence. The domain accepts and supersedes business results. ActivityMonitoring reports semantic outcomes and correlation.

| Capability | Admission and completion | Recovery through existing entry points |
| --- | --- | --- |
| Registry initial assignment | Discovery or operator scheduling submits one `film_id:` per job. The synchronous loaders retain their budgets and result contracts. Acceptance commits selected membership. Zero matches leave the completed assessment unapplied, with existing warnings. | Retry through the assignment job or operator path. Resolve compatible judgment and assessment independently. Existing initial-only admission still applies. |
| Ratings scoring | A saved rating, existing viewer reassessment request, or authorised policy reconciliation admits applicable scoring. Accept the coherent set or finish with a valid no-op. Acknowledge the reassessment request for its revision after applicable work completes. | Keep pending requests, job concurrency and rating freshness. If a Profile judgment or score write fails, retry through the existing job path and reuse earlier committed evidence or assessment. |
| Glutton Profile refresh | Changed journals create or supersede a `TasteProfileRefreshRequest` generation. Scheduled dispatch, authorised manual refresh and explicit reconciliation use the existing job. Policy-only reconciliation uses GoodJob and does not create a journal request. Acknowledge only the captured generation after publication or a valid no-op. | If processing fails after inference, GoodJob records the failed attempt and ActivityMonitoring provides visibility. The journal request remains outstanding. A later eligible dispatched execution reuses the inference. Preserve generation-specific acknowledgement and release the processing marker as today. Policy-only failures recover through GoodJob or the authorised reconciliation or operator entry point. |

Persisting upstream work or finding a missing downstream artefact does not dispatch anything. Keep explicit external triggers, business effects at acceptance, and the existing task, job and request entry points. Verify failure, recovery and supersession through those entry points. [Profile refresh job](../app/jobs/ratings/refresh_taste_profile_job.rb) · [Scheduled dispatch](../app/services/ratings/taste_profiling/dispatch_pending_profile_refreshes.rb) · [Refresh request](../app/models/ratings/taste_profile_refresh_request.rb) · [Reassessment job](../app/jobs/ratings/reassess_rating_qualities_job.rb)

## Retirement decisions for Ratings and Profile

These are design gates for the owning slices. Neither retirement is authorised by the Registry decision.

**4C Ratings.** Preserve every rating revision and applied score, including classification, source, quality meaning and evidence required to explain the score. Group by rating and applied assessment once. Preserve the maximum applied assessment ID choice for each revision and its original comparison time (`created_at`). Check `RatingQuality.current_rating_qualities_for_user`, `RatingQualityChanges` and `FlowQualityActivity` against all prior groups, including equal scores, superseded ratings and activity windows. Derive rating and assessment through the set. Inspect the score-source trigger before dropping keys. A same-owner key is justified where it enforces lineage. Avoid copying journal text, Profile summaries or probabilities into each composition when immutable same-owner references suffice.

Trace inherited journal and implicit Profile answers across previous assessments, frozen definitions, reaction, policy coverage, latest Profile chronology and pending reassessments. **Maintainer decision** required on the minimum frozen explanation and admission evidence, which linked assessments remain necessary and how the trigger will enforce source consistency. Prove equivalent comparisons, historical explanations and deletion replay before removing any raw or failed processing history. A seemingly unapplied row can supply another result.

**4D Glutton Profile.** Published revisions currently read summary from synthesis output. The incremental basis uses evidence and annotations, and policy admission depends on the captured prompt and schema. Preserve revision identity, order, publication time, preview linkage, summary, eligible notes, citation targets, offsets and remapping context. Check Home, Profile, Ratings, pending refresh generations and transactional reassessment. Prove equivalent empty, clearing and generated no-pattern cases. Derive owner through the profile and exact synthesis or inference where safe, retaining composite owner keys for private isolation. Store native output once and process citations separately.

**Maintainer decision** required on keeping a minimal linked synthesis or moving durable publication fields to an immutable projection. Establish the necessary evidence for incremental refresh and policy comparison first. Retire redundant request or response bodies only after every published revision and its consumers are independent of them. Preserve account deletion and restore replay for unpublished dependencies too.

## Migration and release sequence

Rails replays migrations and schema dumps are disabled. Check actual PostgreSQL catalogue constraints and row counts in the owning slice before sizing locks or validating a backfill. Inspect pending/retrying jobs by class and argument shape, without printing private content. Prefer bounded transactions for baseline creation and index/constraint validation. Add nullable columns and FK targets first, populate under a stable writer window, verify, then enforce required keys. Migration code uses SQL or migration-local storage declarations and cannot call Rails domain operations or jobs. No automatic reconciliation or inference.

4B and 4C change authority and uniqueness. Old web/worker writers can omit the new member links and old readers can see duplicate history as current, so a mixed-writer release of the new shape is unsafe. 4D changes published shapes an old reader cannot interpret. Each slice’s code remains independently mergeable only with a verified cutover plan. Existing CI-gated auto-deploy means enabling migrations on merge without coordinating both services is unsafe. Follow the [shared coordinated release procedure](development.md#coordinated-incompatible-releases) and the owning slice’s controls. If the representative rehearsal cannot fit the approved window, split expand/backfill/cutover/contract into separately reviewed units within the slice, using a read-compatible bridge. [Glutton deployment workflow](development.md) · [Hosted verification](operations/third_party_services.md#production-deployment-validation)

| Slice | Changes and preservation checks | Release and rollback |
| --- | --- | --- |
| **4B Registry** | Observe only actual links, including manual and mixed origins. Check exact identities, timestamps, heads, absences and original processing rows before retirement. Compare again after removing member origins and old assessments. Check admin, Ratings, recommendations and export. | Drain `film_ids:` before `film_id:`. Follow the [two gates](operations/registry_attribution_cutover.md#execution-and-verification). No old build on the final schema. Hold for forward repair or tested recovery. |
| **4C Ratings** | Add batch storage and assessed shape, set and score links, head and FK/index changes. Build one historical set per `(rating_id, rating_quality_assessment_id)` with members. Head matches old MAX applied assessment, including historical ratings. Retain exact score/classification/source and trigger behavior. Baseline retries key on the legacy group, with no second baseline created. Diff current tuples by user/rating/quality and compare historical group counts, initial vs previous comparisons and session activity clocks. Verify all empty/unaccepted cases. Keep `AssessRatingQualitiesJob(rating_id)` and `ReassessRatingQualitiesJob(user_id, profile_revision_id)` and existing durable request acknowledgment. | Drain old score writers. A downgrade to the old uniqueness and MAX-assessment read cannot represent multiple sets from one assessment, or an empty head. Use a cutover-aware fallback preserving all committed history. Otherwise keep services gated and roll forward. Restore a pre-cutover snapshot only under the operations recovery decision, including replay of deletions and explicit disposition of intervening data. |
| **4D Profile** | Add the inference table and conditional validated synthesis branches, keys and indexes. Resolve business dependencies above. Verify exact profile revision IDs, synthesis links, evidence, summaries, citation slices, latest heads and pending request states before/after. Keep `RefreshTasteProfileJob(user_id, manual:)`, dispatcher and existing reassessment job contract. No-clearing/no-inference and valid generated no-pattern remain distinguishable. Test owner deletion with only an unpublished inference or synthesis, and retry with a pending publication. | Drain readers and writers. Require a verified recovery copy and a fallback capable of reading all retained history or hold and roll forward. |
| **4E Closeout** | Verify combined workload regressions, concurrency, queued old payloads, restore replay and privacy. Confirm no historical or downstream accounting regressions. Search for obsolete readers and remove only superseded active plumbing. Account for every remaining processing dependency and duplicate key. Verify all four diagrams per workload. No automatic data sweep or destructive migration in closeout. | Rehearse cross-slice rollback and confirm production verification requirements before any release. Stubs are the required proof. If a future approved release needs live verification, agree budget/fixtures and use a bounded ordinary operation after matching live SHAs are verified. |

Each slice checks schema flags, representative row equality, mismatched composite FKs, orphan and duplicate detection, chosen current heads, and retrying the baseline migration on a copy. Verify business equivalence and recovery before any approved retirement. Retain valid new work. Do not down-migrate by deleting accepted or unaccepted content introduced after cutover. Render health and one completed worker job are separate checks. Include release baselines for size, locking time and old payload inventory as review evidence in each owning PR.

## Complexity and removal

- Keep native RubyLLM Judge/Agent configuration and the existing technical response compatibility boundary. `ObtainFilmQualityJudgment` owns one independently useful output. Ratings adds persistence at the existing evidence checks. No generic interface or session framework is needed. Keep `AssignInitialFilmQualities`, `ScoreRatingQualities` and `RefreshTasteProfile` as their owning orchestrators. Extract the acceptance coordination from each orchestrator and retain aggregate mutation methods. The new acceptance services earn their place through locking, eligibility and transaction coordination.
- Remove duplicate new response/body copies and assessment-to-assessment evidence reconstruction once normalized lookups and owning validation take over. Replace Ratings’ `EvidenceJudgmentSession` response collection and in-memory “previous assessment” retry path with direct native calls and committed dependencies. Preserve direct origin, explicit coverage, stable UUIDs and necessary historical evidence. Rework validators around persisted dependency scope and exact coverage instead of revalidating copied response collections.
- Registry and Ratings can share conventions while their models stay independent. Registry preserves manual memberships and initial-only admission. Ratings has a private rating lineage, profile chronology and a separate scoring policy. Profile uses revisions with known publication order and needs no quality-set model. Use the existing `TasteProfileSynthesis` for validated processing and keep one technically valid native result in the inference and reference it from processing.
- Film Analysis can later accept a validated film/cut-scoped submission from a human, Codex-assisted specialist, RubyLLM or a deterministic operation. Read exact approved dependency IDs, hold review findings and approvals against exact submissions or plans, and distinguish accepted knowledge from published brief. A render-only fix can reuse the reviewed knowledge revision. Define scheduling, retention and licensing in Increment 7. Private journals stay outside that pipeline.

## Review decisions and verification

| Decision | Evidence required in later slices |
| --- | --- |
| **D1** meaningful artefacts | 4B selection failure and 4C second-call failure leave validated batches. 4D citation failure leaves the inference without a validated synthesis. Malformed responses cannot be reused. No-provider paths create no inference rows. |
| **D2** compatible ownership | Stub dispatch counts for identical attempts, independent inference/selection/composition/scoring/processing changes, profile revision and rating revision changes, partial coverage, unknown legacy versions, and same-user and foreign-user isolation. Repeat under concurrent workers and verify deterministic origins. |
| **D3** acceptance and history | Whole-set replacements, current/empty/unapplied/superseded permutations, same-assessment different-scoring versions, head conflicts and stale catalogue/rating/profile inputs. Check actual catalogue, recommendation, preference and activity consumers against migrated fixtures. Profile publication cannot regress the head or enqueue twice. |
| **D4** transaction and operational boundaries | Inject errors at each insert and application/enqueue step. Prove upstream commits survive and accepted state stays coherent. Exercise account deletion and restore replay with unaccepted and historical private artefacts. Check provider stub wire shapes, zero native retry, metadata-only spans and usage attribution. |
| **D5** Film Analysis portability | Review future submission → exact review/approval → accepted knowledge → published brief against the revised proposal. Demonstrate the render-only correction scenario without adding runtime infrastructure. |

Existing evidence includes [Registry assignment and rollback](../test/services/registry/quality_management/assign_initial_film_qualities_test.rb), [Registry concurrency](../test/services/registry/quality_management/quality_assignment_concurrency_test.rb), [catalogue migration](../test/migrations/film_quality_catalogue_migration_test.rb), [Ratings scoring](../test/services/ratings/quality_scoring/score_rating_qualities_test.rb), [failed profile judgment](../test/services/ratings/quality_scoring/score_rating_qualities_persistence_test.rb), [Ratings reconciliation](../test/tasks/ratings_reconciliation_test.rb), [Profile publication](../test/services/ratings/taste_profiling/refresh_taste_profile_test.rb) and [Identity deletion replay](../test/services/identity/account_administration/account_deletion_log_test.rb). Tests define current behavior and regression targets. Later tests use the configured provider boundary and normal job/model entry points.

### Compatibility and recovery scenarios

Every production scenario starts via an eligible job, operator or ordinary application request. Reconciliation applies only to the explicitly authorised scope. A current read returns existing authority while any requested work is pending.

| Scenario | Registry attribution | Ratings scoring | Glutton Profile |
| --- | --- | --- | --- |
| Unchanged inputs and policies | Initial assignment is ineligible once assigned. An eligible retry of an unapplied assessment reuses its batch and selection. Zero selected qualities remain unapplied. | Covered ordinary work is a no-op. An admitted replay resolves compatible judgments and assessment and returns equivalent scores. | Both ordinary and explicitly admitted refreshes keep the compatible inference, synthesis and revision after an identical journal resubmission. Zero dispatches, writes of new artefacts or reassessment enqueues. |
| Relevant evidence changes | For an unassigned film a changed source or relevant question definition can require a fresh judgment. A category-cap-only snapshot change requires selection only. | Changed notes on a new rating revision require its applicable journal judgment. A new published Profile affects eligible unresolved questions. Reuse unaffected coverage within the same lineage. | Changed journal evidence can require incremental inference, with retained citation mapping. Insufficient evidence clears deterministically when needed. |
| Inference policy changes | For otherwise eligible films, obtain new judgments under the new version and assess before acceptance. | Refresh only the affected, applicable journal or Profile batches. Recompose and accept under active policies. | Rebuild with the active inference policy when applicable and sufficient evidence exists. Validate and publish if eligible. |
| Interpretation policy changes | Reuse a compatible batch and rerun deterministic selection on an unassigned film. | Reuse covered judgments and recompose. If changed precedence opens additional eligible questions, resolve their coverage. | Reuse the compatible inference, including the inference behind the current revision. Reprocess citations and annotations and publish a replacement if eligible. |
| Business policy changes | Initial-only eligibility still gates acceptance. There is no independent changed business policy rollout in 4B. A future separately authorised policy could accept from a compatible assessment where eligible. | Scoring-only reconciliation reuses the assessment and accepts a new set under the new formula. Retain the old set. | Publication follows existing rules in 4D. A future independently changing acceptance policy would validate eligibility from the compatible synthesis. |
| Failure after a commit | Selection failure retains judgment. Acceptance failure retains both. No partial members or head. | Later profile call or composition failure leaves earlier batches. Write failure leaves the assessment and old scores. | Invalid citations or failed processing leave the inference and any captured request outstanding. Publication/enqueue failure leaves the validated synthesis and old head. |
| Duplicate or concurrent execution | One accepted initial set. Competing manual assignment preserves its existing explicit outcome. Artefact insert checks converge on one compatible stored result. | Existing same-rating serialization plus acceptance checks prevent duplicate or regressive sets. A stale rating or impermissible coverage loses. | Equivalent replay reuses current publication; conflicting already-covered work is superseded. A changed head can still permit an eligible advance. Only publication enqueues reassessment. |
| Legacy accepted state without independent inference | Observed membership remains without processing evidence. Accepted films keep initial-only admission. An eligible new attempt may incur one fresh call. | Preserve applied history and required explanations. No admission merely for missing batches. An otherwise eligible operation obtains new evidence as applicable. | Historical revisions and citations remain. A refresh of an otherwise eligible legacy profile may need fresh inference, even when a processing policy is the reason for admission. |

### Review dispositions and remaining checks

| Original finding | Revised disposition |
| --- | --- |
| Published revision incorrectly participates in inference reuse | Match the inference on owner, relevant journal evidence and inference policy. Keep exact prior revision and rating IDs in provenance. Use the publication checks above to prevent stale, duplicate or regressive acceptance. |
| Historical embedded judgments become unavailable for inference reuse at cutover | Accepted trade-off. Preserve existing accepted records, required business evidence and admission against the frozen baseline. Create new separately persisted judgments only during otherwise eligible work. |
| Outer policy checks can suppress eligible downstream work | Separate admission, stage compatibility and acceptance. Reconciliation can scope by accepted coverage and applicability for inference, interpretation and scoring changes. Jobs resolve the actual dependencies after admission. |
| Broken Film Analysis anchor | Link Film Analysis to the maintained artefact model and the increment’s own workflow design. |

The maintainer approved equivalent journal compatibility through acceptance, the inference artefact name, the stable Profile parent and the work-management boundaries. Each owning slice must confirm exact constraints, lock ordering and a feasible approved release window from representative data. If a bounded cutover is infeasible, seek approval for an independently reviewed staged cutover.

[Reconciliation entry points](assessment_reruns.md#planned-artefact-reconciliation) · [Slice review gates](ai_artefact_implementation_plan.md#9-common-slice-pr-review-checklist)
