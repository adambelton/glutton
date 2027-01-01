# AI artefact contracts and cutover design

**Status** The 4A baseline records the starting point. [Registry](operations/registry_attribution_cutover.md#production-outcome), [Ratings](operations/ratings_scoring_cutover.md#production-outcome) and [Profile](operations/profile_cutover.md#production-outcome) completed their production cutovers. The combined verification awaits review.
**Baseline** Merged main `c6e6c07e` (#225), with the same tree as exploratory baseline `5e9e4fea`. Production retirement was recorded at `99ca8021`. This review used source, migrations and tests. Production row counts, live constraints and job populations were outside the review.

The [implementation specification](ai_artefact_implementation_plan.md) governs D1–D5. The exploratory report correctly identified Registry’s durable candidate, Ratings’ existing answer reuse and Profile’s immutable publication history. Its recommendations to defer independent judgment storage and keep Ratings and Profile proposals inside the application transaction are superseded by D1 and D4. Before 4C, Ratings reuse started from the latest *applied assessment*, which limits which earlier successes are visible. The plan’s reference to a prior source “evaluation” describes a legacy JSON key. New dependencies refer to the originating validated result. The earlier product and Registry guidance that omitted accepted-set history conflicts with D3. The revised guidance preserves historical scoring ownership and records retained Registry sets as agreed future behavior. [Product brief](product_brief.md#53-sources-accepted-changes-and-historical-scores) · [Registry requirements](film_quality_requirements.md#historical-score-records)

## Current implementation inventory

This inventory records the 4A starting point. For the 4B implementation and the incompatible release boundary see [Registry operations and reader changes](operations/registry_attribution_cutover.md).

| Workload | Entry points and producers | Persisted shape, acceptance and recovery |
| --- | --- | --- |
| Registry | Catalogue loading and `AssignInitialFilmQualitiesJob` reach `AssignInitialFilmQualities#call`. It admits sourced, unassigned films and captures the ordered vocabulary. `AssessInitialFilmQualities#call` renders the film title, Wikipedia paragraphs, evidence policy and quality questions, calls `FilmQualityJudge`, validates the complete native response and selects by category. | `FilmQualityAssessment` stores requests, provider call bodies, support, selection decisions, captured source/definitions/categories and completed/failed status. It commits under a film lock before application. A second transaction locks the film and the vocabulary tables in SHARE mode to protect membership, rechecks the vocabulary and calls `Film#apply_initial_qualities!` for source and initial admission. `FilmQuality` rows are authoritative and may carry a same-film assessment link or a manual/unlinked origin. A rollback leaves the proposal. Zero matches leave the film unassigned and eligible for a repeat. |
| Ratings scoring | At 4A, submission and Profile jobs shared a per-rating session lock and journal-first checks. | Evidence was embedded in an assessment committed with scores. The highest assessment ID with rows supplied authority. [4C replacement](#ratings-quality-scoring) |
| Glutton Profile | Pending journal dispatch, authorized profile reconciliation and superuser self-refresh use `RefreshTasteProfileJob` and `RefreshTasteProfile`. Under the active owner lock, capture current ratings joined to films and the current revision. Before 4D, `GenerateTasteProfile` compared notes per film with `NoteComparison`, built the prior claims and changed/uncited note context, invoked `TasteProfileSpecialist` and validated citations. | `TasteProfileSynthesis` stores the rendered request, parsed result and processed narrative, evidence, summary, annotations, provenance and prior basis. `TasteProfileRevision` copies the published text, annotations and note projection. Its unique same-profile synthesis link and descending revision ID already establish publication and history. Under the owner lock, `record_and_apply` checks head and projected evidence, writes synthesis/revision and marks/enqueues reassessment in one transaction. Failure leaves the previous revision current but loses the generation. |

[Registry assignment](../app/services/registry/quality_management/assign_initial_film_qualities.rb) · [Film](../app/models/registry/film.rb) · [Ratings orchestration](../app/services/ratings/quality_scoring/score_rating_qualities.rb) · [Rating acceptance](../app/models/ratings/rating.rb) · [Assessment validation](../app/models/ratings/rating_quality_assessment.rb) · [Profile refresh](../app/services/ratings/taste_profiling/refresh_taste_profile.rb) · [Generation](../app/services/ratings/taste_profiling/refresh_taste_profile/obtain_taste_profile_inference.rb) · [Profile publication](../app/models/ratings/taste_profile.rb)

### Readers affected by cutover

| Reader | Preserve or change |
| --- | --- |
| Registry catalogue eligibility and imports | Scope `Film#film_qualities`, `#qualities`, `#has_film_qualities?`, `.without_qualities`, and callers in `LoadFilm`, `LoadFilms`, initial assignment job and service. Keep actual membership predicates distinct from initial admission if an empty current head exists. |
| Registry catalogue and recommendation match | Route `FilmQualityMembership` and `BrowseCatalogue` filtering and preload/order through current rows. Verify `ViewFilmPage`, admin films and quality category displays, and `CalculateRecommendationMatch` candidate membership, including films with no rows. Change the inverse `Registry::Quality#film_qualities` where used to mean current membership. |
| Registry snapshot extraction | Scope every membership count, row aggregate and linked assessment selection in `script/film_knowledge/extract.sql` to current membership in its one-statement snapshot. Use the set’s owner and optional assessment. Preserve SQLite format 1 with null evidence for baselines and verify any extra read permissions before cutover. [Extractor](../script/film_knowledge/extract.sql) · [Snapshot workflow](../script/film_knowledge/README.md) |
| Ratings definition capture | Read the current Registry head and ordered definitions at every admitted invocation. Recheck both at acceptance. Historical snapshots describe only their originating work. |
| Registry admin evidence | Follow the member’s set to the generated assessment and its judgment. Show source attribution and support when available. An observed membership has no inference evidence, even if a legacy link once existed. |
| Ratings current consumers | Scope members to the pointers of current ratings. Profile totals, evidence counts, Registry film pages, match calculation and unlock all use that relation. Unlock still requires actual members. |
| Ratings historical and activity consumers | RatingQualityChanges selects initial and previous sets by set ID and comparison clock. FlowQualityActivity uses the same clock for the exclusive prior and inclusive recent boundary. Links carry `score_set_id` with viewer and time checks. Ignore old assessment parameters. |
| Profile readers | `TasteProfileRevision#summary`, `#evidence`, `ViewTasteProfile`, Home summary, profile inspection, `ReconcileProfilePolicies` and scoring depend on published state. At the 4A baseline, processing context came from the published synthesis. In 4D only earlier inferences provide incremental context. Verify equivalent published data before retiring embedded formats. The Home and Profile routes and the Ratings evidence judge continue to read published revision text. |

[Catalogue predicate](../app/services/registry/catalogue_queries/film_quality_membership.rb) · [Admin evidence](../app/components/admin/films/association_evidence.rb) · [Rating film](../app/models/ratings/rating_film.rb) · [Current scores](../app/models/ratings/rating_quality.rb) · [Historical score SQL](../app/services/ratings/quality_scoring/rating_quality_changes.rb) · [Activity](../app/services/ratings/quality_scoring/flow_quality_activity.rb) · [Profile revision](../app/models/ratings/taste_profile_revision.rb)

## Proposed quality-set storage and authority

Keep the existing assessment and member models. Add `Registry::FilmQualitySet` and `Ratings::RatingQualitySet`, each owned by its own aggregate. A set is the identity of one whole accepted output. An assessment alone cannot represent a mixed historical film or distinguish two score sets calculated from one assessment under different weights.

| Relationship | Proposed storage and constraints |
| --- | --- |
| Aggregate to sets | `film_quality_sets.film_id` and `rating_quality_sets.rating_id` required. Unique `(id, owner_id)` targets for composite FKs. Index each `(owner_id, id)` for history. Registry keeps restrictive catalogue access, Ratings follows rating deletion. |
| Set to assessment | Registry requires a same-film assessment for generated sets and prohibits one for all observed sets. Ratings requires a same-rating assessment and scoring version only on generated sets. |
| Set to members | Use required set and quality FKs and unique `(set_id, quality_id)`. Registry removes both direct owner and provenance keys after verification. Ratings likewise derives both through the set. Verify complete immutable membership before the head changes. |
| Aggregate to current set | Nullable `films.current_film_quality_set_id` and `ratings.current_rating_quality_set_id` with composite same-owner FKs. A single pointer is the current authority. A NULL head with saved assessments is unapplied. A head with no members is accepted empty. Earlier accepted sets remain readable through history. Current Ratings reads also require the latest rating revision. For private cascades use non-restricting, transaction-safe head referential semantics and test a complete owner delete/restore replay including the FK cycle. |
| Set lineage | Generated sets carry acceptance time and business policy version. Registry observations carry only `baseline_observed_at`. Ratings uses comparison_at for historical comparison and generated acceptance. Only observed sets have baseline_observed_at. Never invent dates, versions or provenance. |

Only create sets in the acceptance transaction, except for observed legacy groups during cutover. Capture expected head on entry, resolve dependencies out of transaction, then recheck the owner, expected head, applicable versions, freshness and completeness under the owning lock. Return an existing equivalent head for safe workflow re-entry with the same dependencies and business version. For quality sets, reject an incompatible intervening head against the captured acceptance context. Profile uses the evidence and policy coverage rules below. Keep the Registry operator action’s explicit already-assigned outcome. A return to an earlier result after a distinct accepted head requires an eligible new acceptance and a fresh set identity. Avoid permanent uniqueness by assessment and policy that would prohibit that history. Rating and Registry empty results continue to follow current admission. The model storage can represent an empty accepted head, while Registry initial zero matches remain unapplied and Ratings keeps the no-qualities no-op.

**Illustrative rows.** Legacy film 40 has quality 2 from assessment 81 and a manual quality 7. Baseline set 19 has both original member rows, no retained assessment at either level and an observation time. Its head is 19. A future domain-level replacement of 19 with set 20 atomically retains both histories. Under this increment only tests exercise replacement. Rating 90 has scores from assessment 51 at scoring v1 in set 200. Scoring v2 can accept set 201 referencing the same 51 with different scores. Current readers see 201 and historical activity can still read 200. A persisted assessment 52 after a failed application has no set or authority.

[Registry constraints](../db/migrate/20261029130000_create_film_quality_catalogue.rb) · [Ratings observation and integrity](../db/migrate/20261231120000_observe_rating_quality_sets.rb) · [Processing retirement and final constraints](../db/migrate/20261231130000_retire_rating_processing_history.rb)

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
  Gate -->|Missing or already assigned| Stop[Capability and job report removed or already assigned]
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
        jsonb probabilities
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

Slice 4C implements the following contract. The [scoring design](ratings_scoring_design.md) owns scoring examples and the [coordinated runbook](operations/ratings_scoring_cutover.md) owns release gates. The old Ratings row in the starting inventory describes the system being replaced.

#### Ownership and authority

```mermaid
erDiagram
    User ||--o{ RatingFilm : owns
    RatingFilm ||--o{ Rating : revisions
    Rating ||--o{ RatingQualityJudgment : originates
    RatingFilm ||--o{ RatingQualityJudgment : "same lineage FK"
    TasteProfileRevision o|--o{ RatingQualityJudgment : "Profile only"
    Rating ||--o{ RatingQualityAssessment : owns
    FilmQualitySet ||--o{ RatingQualityAssessment : "Registry basis"
    RatingQualityJudgment o|--o{ RatingQualityAssessment : "same rating journal"
    RatingQualityJudgment }o..o{ RatingQualityAssessment : "Profile question origins"
    TasteProfileRevision o|--o{ RatingQualityAssessment : "when relevant"
    Rating ||--o{ RatingQualitySet : history
    Rating o|--o| RatingQualitySet : "same rating current pointer"
    RatingQualityAssessment o|--o{ RatingQualitySet : "generated only"
    RatingQualitySet ||--o{ RatingQuality : contains
    Quality ||--o{ RatingQuality : identifies
```

A set has a comparison clock. On generated sets it records acceptance and accompanies a required same-rating assessment and scoring version. Observations have a separate observation timestamp and retain the earlier comparison clock without asserting an exact acceptance date. On both shapes a member has only the set, quality, score, source, identity and timestamps. The set and assessment repeat the rating key to enforce same-owner foreign keys. A judgment repeats the rating film key to enforce the original lineage and index cross-revision Profile candidates. Published revisions have foreign keys and viewer validation. The bounded map links each Profile question ID to a batch, validated as complete groups on the same lineage, revision, reaction and definitions. No individual answer rows or separate coverage record. Private deletion removes these records through the same account root.

#### Capability and producers

Solid arrows are calls. Dotted arrows identify persisted outputs. The two checks share local question rendering, size limits, technical response validation and provenance formatting in `EvidenceJudgmentRequests`. Each native Judge owns its versioned question scope. Each check renders the requested IDs from that policy and requires the complete native response. The judgment validates equal nonempty groups across requested definitions and exact probability coverage. Reuse compares the recorded group in full, including extra questions. Neither model enumerates the Judge's questions. Only the native call translates and sanitises unexpected provider failures. Preparation, validation and accounting faults retain their own exceptions.

Each acquisition operation resolves its Judge policy and model when called. Validate complete responses before committing them. For reuse compare the applicable input, policy and full rendered question scope, trusting the probabilities already committed. An absent required question group is a compatibility miss. Do not repeat probability validation or use inference to repair database corruption.

```mermaid
flowchart TD
  O[ScoreRatingQualities] -->|read live evidence| E[RatingFilm and TasteProfile]
  O -->|rating, set, definitions, revision, checks| A[AssessRatingQualities]
  A -->|all applicable definitions| J[ObtainJournalJudgment]
  A -->|unresolved groups only| P[ObtainProfileJudgments]
  J -->|configured scope and native call on miss| JJ[JournalEvidenceJudge]
  P -->|configured scope and native call for missing groups| PJ[ProfileEvidenceJudge]
  J -.-> B[(RatingQualityJudgment)]
  P -.-> B
  A -->|probabilities by question| I[InterpretQualityEvidence]
  A -.-> D[(RatingQualityAssessment)]
  O -->|resolved assessment, head, scoring version| C[AcceptRatingQualityScores]
  C -->|locked mutation| R[Rating]
  R -->|resolved_evidence_for each quality| D
  R -->|rating value, resolved source and determination| S[RatingQualityScores]
  S -->|signed score| R
  R -.-> H[(RatingQualitySet and members)]
```

#### Conditional dependency resolution

```mermaid
sequenceDiagram
  participant O as ScoreRatingQualities
  participant A as AssessRatingQualities
  participant J as ObtainJournalJudgment
  participant I as InterpretQualityEvidence
  participant P as ObtainProfileJudgments
  participant C as AcceptRatingQualityScores
  O->>A: Current rating, film set, definitions, revision, checks and context
  opt Rating has a journal
    A->>J: Rating and complete definition scope
    Note over J: Resolve Judge policy here. Match scope or validate and commit a new batch
    J-->>A: Journal batch
  end
  alt Same journal basis and composition version
    Note over A: Read prior journal decisions to determine unresolved IDs
  else New basis with notes
    A->>I: Recorded journal answers per quality
    I-->>A: Journal determinations including undecided
  end
  opt Unresolved qualities and nonempty published Profile
    A->>P: Origin lineage, reaction, revision and unresolved definitions
    Note over P: Resolve Judge policy here. Match whole groups and commit validated misses
    P-->>A: Original batch for each required group
  end
  alt Exact dependencies and composition already stored
    Note over A: Use compatible assessment
  else New composition
    opt Profile groups resolved
      A->>I: Recorded Profile answers per eligible quality
      I-->>A: Profile determinations including undecided
    end
    Note over A: Validate and commit or take compatible winner
  end
  A-->>O: RatingQualityAssessment
  O->>C: Rating, assessment, expected head and scoring version
  opt New acceptance under the expected head
    C->>Rating: Apply the resolved assessment
    Rating->>RatingQualityAssessment: resolved_evidence_for each quality
    RatingQualityAssessment-->>Rating: Source and determination or rating baseline
    Rating->>RatingQualityScores: Rating value, source and determination
    RatingQualityScores-->>Rating: Signed score
    Note over Rating: Publish members, set and head together
  end
  C-->>O: Current set, replacement or supersession
```

A missing journal leaves all definitions unresolved. Fully resolved journal work ignores Profile publication entirely. Otherwise an absent or empty Profile requires no inference. A published clearing revision can replace prior Profile-dependent scores. The assessment records a relevant published revision even when empty. A negative inferred result has actual origins and an explicit undecided entry. No consumer reconstructs answers from decisions.

#### Ordinary workflow and compatibility

```mermaid
flowchart TD
  T[Submission, pending viewer scoring request or authorised candidates] --> L[Serialise the rating in GoodJob and with advisory lock]
  L --> G{Active owner and current rating?}
  G -->|No| X[Removed or superseded]
  G -->|Yes| Q{Current accepted qualities?}
  Q -->|No| N[No work and no empty set]
  Q -->|Yes| J[Resolve applicable journal and Profile groups]
  J --> A{Exact batch IDs, scope and composition version?}
  A -->|Yes| D[Use saved assessment]
  A -->|No| W[Commit new interpretation]
  D --> F{Fresh under acceptance locks?}
  W --> F
  F -->|No| S[Retain current authority and report stale work]
  F -->|Yes| B{Current set has same assessment and scoring version?}
  B -->|Yes| V[Verify current membership and return unchanged without writes]
  B -->|No| H{Expected head unchanged?}
  H -->|No| X
  H -->|Yes| R[Commit set, members and pointer together]
```

`Rating#rating_quality_sets` owns all history. `Rating#rating_qualities` follows `current_rating_quality_set`, mirroring Film. A generated set has its own ID even when it reuses the assessment. Keep the named `score-rating-qualities` operation for correlation with both job paths. Record the assessment and returned set IDs independently. Returning the captured head reports `already_scored`, a new head reports `scored`, and losing freshness reports `superseded`. Expected ineligibility and errors remain distinct. Only the assessment resolves journal precedence and the source of a contribution. Scoring receives the rating value, source and applicable determination.

A scoring change alone follows the saved assessment branch. A composition change can reuse all applicable judgments. Changing a relevant input or inference contract affects only the checks that consume it. If Profile batch 43 now supplies questions previously answered by 32 alongside journal 31, only a composition referring to 31 and 43 can satisfy the request. A previously interrupted matching composition wins over another write. Changes in Registry content or deployed policy never schedule these operations.

#### Retry and recovery

```mermaid
flowchart TD
  J[Journal if required] --> P[Profile if required]
  P --> A[Interpretation]
  A --> B[Transactional acceptance]
  J -->|Failure| F[Fail job without a failed artefact]
  P -->|Failure| K[Retain journal batch]
  A -->|Failure| M[Retain both applicable batches]
  B -->|Failure| R[Roll back publication and retain assessment and previous head]
  K --> F
  M --> F
  R --> F
  F --> U[Keep current authority and any pending viewer request]
  U -.->|Authorised retry| O[Ordinary job resolves current inputs again]
  O --> J
  B -->|Complete or compatible| C[Continue remaining ratings]
  C --> E[Acknowledge only matching pending revision after completion]
```

The viewer job keeps its serial request boundary. It stops on supersession, and a failure leaves the obligation outstanding. Individual scoring jobs remain independently schedulable. A retry can repeat an uncommitted external call. There is no automatic provider retry or exactly-once charge guarantee.

#### Observation and retirement

```mermaid
flowchart TD
  I[Isolate all writers and verify recovery] --> C[Snapshot history, requests, generations and private job digests]
  C --> A[Audit all sources against original decisions]
  A -->|Unknown or unapplied| X[Keep holds and investigate]
  A -->|Resolved| O[Observe groups and correct sources without recalculation]
  O --> V{Business controls, requests and job relationships match?}
  V -->|No| X
  V -->|Yes| G{Separate retirement approval and recovery ready?}
  G -->|No| X
  G -->|Yes| D[Retire old processing, member links, classification and trigger]
  D --> R{Repeat work and history controls, schema and reader checks}
  R -->|Mismatch| X
  R -->|Pass| H[Controlled startup, worker health and reopening]
```

### Glutton Profile refresh

#### Layers and ownership

```mermaid
flowchart TD
    R["RefreshTasteProfile"] --> J["JournalEvidence and NoteComparison"]
    R --> O["ObtainTasteProfileInference"]
    R --> B["BuildTasteProfileSynthesis"]
    R --> P["PublishTasteProfile"]
    J -. "current journals" .-> O
    O --> S["TasteProfileSpecialist via RubyLLM Responses"]
    O -. "valid specialist result" .-> I[(TasteProfileInference)]
    I -. "compatible context" .-> O
    I -. "narrative, conclusions and quotes" .-> B
    J -. "citation mapping" .-> B
    B -. "in-memory projection" .-> P
    P --> V[(TasteProfileRevision)]
    V -. "original journal IDs" .-> A[(Rating)]
```

#### Service interaction

```mermaid
sequenceDiagram
    participant Job as RefreshTasteProfileJob
    participant R as RefreshTasteProfile
    participant J as JournalEvidence
    participant O as ObtainTasteProfileInference
    participant S as TasteProfileSpecialist
    participant B as BuildTasteProfileSynthesis
    participant P as PublishTasteProfile
    Job->>R: Request viewer refresh
    R->>J: Capture under active owner lock
    J-->>R: Eligible journal evidence
    alt No publication and no journals
        R-->>Job: No initial evidence
    else Resolve current work
        opt Sufficient journals under current policy
            R->>O: Resolve inference for evidence and owner
            opt No compatible result
                O->>S: Full input or compatible inference plus changes
                S-->>O: Structured response
                O->>O: Enforce specialist policy before independent commit
            end
            O-->>R: Valid compatible inference
        end
        R->>B: Supply evidence and inference or clearing
        B-->>R: Publication fields
        R->>P: Supply projection and captured evidence
        P->>J: Refresh under active owner lock
        P->>P: Check dependencies, current head and freshness
        P-->>R: Existing revision or atomic publication with scoring
        R-->>Job: Successful result
    end
    Job->>Job: Acknowledge only the captured generation on success
```

#### Ordinary execution and compatibility

```mermaid
flowchart TD
    A["Invoked refresh"] --> Z{"No publication and no journals?"}
    Z -->|Yes| Y["No initial work"]
    Z -->|No| B{"Sufficient under current policy?"}
    B -->|No| C["Project clearing without inference"]
    B -->|Yes| D{"Matching owner, evidence, model and inference policy?"}
    D -->|Yes| I[(Compatible inference)]
    D -->|No| E{"Usable same-policy inference with continuous coverage?"}
    E -->|Yes| F["Previous inference and journal changes"]
    E -->|No| G["All eligible journals without prior context"]
    F --> H{"Specialist contract met?"}
    G --> H
    H -->|No| X["Stop without a successful artefact"]
    H -->|Yes| I
    I --> J["Derive annotations and publication fields"]
    C --> K{"Fresh and eligible?"}
    J --> K
    K -->|Equivalent| L["Keep revision and citations"]
    K -->|Advances coverage| M["Commit revision, scoring request and job"]
    K -->|Stale| N["Reject and preserve current revision"]
```

#### Failure and recovery

```mermaid
flowchart TD
    A["Valid inference for journals A and B"] --> B{"Projection and publication succeed?"}
    B -->|Yes| C["Published revision"]
    B -->|No| D["Keep inference and prior published state"]
    D --> E{"Next eligible invocation"}
    E -->|Same inputs| F["Recompute projection without a call"]
    E -->|Journal C added under same policy| G["Extend unpublished inference for A and B"]
    E -->|New inference policy| H["Use all eligible journals without prior conclusions"]
    E -->|Insufficient journals| I["Clear without a call"]
    F --> J["Retry publication with fresh checks"]
    G --> K["Validate and commit new inference"]
    H --> K
    K --> F
    I --> J
```

#### Publication and lineage

```mermaid
erDiagram
    User ||--o| TasteProfile : owns
    TasteProfile ||--o{ TasteProfileInference : owns
    TasteProfile ||--o{ TasteProfileRevision : publishes
    TasteProfileInference o|--o{ TasteProfileInference : basis
    TasteProfileInference o|--o{ TasteProfileRevision : informs
    TasteProfileRevision }o..o{ Rating : references
    TasteProfileInference {
        bigint basis_inference_id FK
        string inference_policy_version
        jsonb evidence
        jsonb result
        jsonb provenance
    }
    TasteProfileRevision {
        bigint taste_profile_inference_id FK
        string processing_policy_version
        text profile
        text summary
        jsonb annotations
        jsonb journal_references
    }
```

The dotted relationship uses exact journal IDs in the publication manifest. Basis and direct inference links enforce the same Profile in PostgreSQL. Clearing and observed revisions need no inference.

### Workload comparison for 4D

| Role | Registry | Ratings | Glutton Profile |
| --- | --- | --- | --- |
| Public call and GoodJob scope | `AssignInitialFilmQualities`, `AssignInitialFilmQualitiesJob` per film | `ScoreRatingQualities`, `ScoreRatingQualitiesJob` per saved rating and `ScoreRatingQualitiesForUserJob` over current ratings for one viewer | `RefreshTasteProfile`, `RefreshTasteProfileJob` per viewer |
| Outstanding work | Initial-only admission, no replacement request | `RatingQualityScoringRequest` targets one published revision per viewer, conditional acknowledgement | `TasteProfileRefreshRequest` generation per viewer, existing processing markers and dispatcher |
| Native acquisition | `ObtainFilmQualityJudgment` calls `FilmQualityJudge` | `ObtainJournalJudgment` and `ObtainProfileJudgments` call `JournalEvidenceJudge` and `ProfileEvidenceJudge`. Plural covers several batches. `EvidenceJudgmentRequests` prepares and validates local native calls | `ObtainTasteProfileInference` calls `TasteProfileSpecialist` on a miss |
| Inference records | `FilmQualityJudgment` in `film_quality_judgments`, film, input, decimal quality ID string → probability | `RatingQualityJudgment` in `rating_quality_judgments`, rating and film lineage, optional Profile revision, input, question ID → probability | `TasteProfileInference` in `taste_profile_inferences`, profile, optional basis inference, source evidence and complete structured result |
| Policy and provenance | Jev v1 questions in Judge, selection separate | Jev journal v2 and Profile v1 assets, `MAXIMUM_QUALITIES` 560, independent composition | Native Responses v2 prompt and schema. Basis and changes explain production only. All three retain model, inference version and available usage on originating work |
| Interpretation | `AssessInitialFilmQualities` → `FilmQualityAssessment` in `film_quality_assessments`, judgment, selection policy v1, threshold and reasons | `AssessRatingQualities` → `RatingQualityAssessment` in `rating_quality_assessments`, journal judgment, Profile origins, definitions, determinations and composition v1 | `BuildTasteProfileSynthesis` → in-memory processing v1 projection, formatted text, annotation ranges and mapped references |
| Acceptance and authority | `AcceptInitialFilmQualities` → Film, acceptance v1, current `FilmQualitySet` in `film_quality_sets`, members in `film_qualities` | `AcceptRatingQualityScores` → `Rating#accept_quality_set!`, scoring v1, current `RatingQualitySet` in `rating_quality_sets`, members in `rating_qualities` | `PublishTasteProfile` → `TasteProfile#publish_revision!`, highest accepted `TasteProfileRevision` ID in `taste_profile_revisions` |

**4D consistency audit.** Each capability owns its directory and explicitly supplies dependencies to its producers. Each producer enforces its own contract and commits independently valuable work before the next failure boundary. The owner checks live eligibility and accepted coverage before publishing. All three preserve historical business state without manufactured processing links. New sets reference assessments. New generated revisions reference inferences directly. Each workload reports business intent and outcomes through `ActivityMonitoring`. Only native dispatch incurs usage. GoodJob tracks attempts. An accepted film is ineligible for another initial assignment, while scoring and refresh can reconcile compatible current results. Incremental requests belong to Profile alone. A clearing synthesis requires no inference. A changed processing version can reinterpret a committed inference. No shared workflow abstraction follows from these similarities.

Selection reasons explain catalogue membership. Evidence determinations interpret a reaction before signed scoring. Keep the frozen `BASELINE_SCORES` lookup, historical `comparison_at` boundaries and observation timestamps separate. The external SQLite field remains `support`. All workload jobs resolve compatibility after admission. No producer schedules work when it writes a dependency. The [coordinated runbook](operations/profile_cutover.md) covers stored names, operators and history.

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
      evidence_judgment_requests.rb
      obtain_journal_judgment.rb
      journal_evidence_judge.rb
      obtain_profile_judgments.rb
      profile_evidence_judge.rb
      interpret_quality_evidence.rb
      accept_rating_quality_scores.rb
  ratings/taste_profiling/
    refresh_taste_profile.rb
    refresh_taste_profile/
      journal_evidence.rb
      note_comparison.rb
      obtain_taste_profile_inference.rb
      taste_profile_specialist.rb
      build_taste_profile_synthesis.rb
      publish_taste_profile.rb
```

Version the effective policy independently of its representation. Keep small policies in Ruby and colocate longer prompt or schema files when they improve readability. Judges and Agents own native configuration, specialists own instructions and schemas, interpretation operations own deterministic rules, and models own mutable vocabulary. Registry v1 moved to the Judge without changing the wire contract. Only selection owns the threshold. Retain exact versions on new artefacts. Verified observations have no processing policy. Keep `Ratings::RatingQualityScores` in its existing model role for the rating’s calculation. Published readers, activity readers, job admission and reconciliation stay in their current capability areas. Slice 4D splits `GenerateTasteProfile` into inference, projection and publication. Store the complete validated result on `TasteProfileInference` and accepted fields on `TasteProfileRevision`.

No current peer capabilities justify a shared directory in these layouts. If future Registry reattribution uses initial attribution’s Judge or selection, a `QualityManagement::Shared` directory is appropriate only if attribution and reattribution are peer capabilities. If one naturally specialises the other, keep the shared operations with the encompassing capability. Leave any reattribution decisions to its own work. Foundation continues to own configuration and telemetry.

## Compatibility and production ownership

Apply the [three decisions](ai_architecture_standardisation.md#validity-compatibility-and-acceptance) in Slice 4E and every later AI review. **Validity** is established by a producer before persistence. A complete Registry probability batch, Ratings evidence judgment or Profile specialist result must fulfil its entire producing contract. **Compatibility** is determined by that producer on invocation against the inputs and policies below, including during recovery. A mismatch supersedes earlier work without changing its validity. **Acceptance** is local to each consumer. Selection, composition and projection apply their own rules to trusted inputs. Business acceptance checks live eligibility and establishes authority while retaining earlier history. A downstream rejection never erases valid inputs. The same applies to Film Analysis submissions after synthesis failure, editorial rejection or publication failure.

Require an independently enforceable contract and useful recoverable work for every persisted layer. Use immutable associations for dependencies. Orchestration passes resolved results between owners. Keep failed attempts operational and verify rejection, reuse and acceptance separately without new generic infrastructure.

A released version is immutable within its owning policy. Maintain existing inference numbers for identical effective contracts and start separately owned deterministic policies at v1 with unchanged rules. A model, question, schema, effective request setting or rendering rule change that alters the inference contract advances its inference version. A deterministic interpretation or acceptance change advances the policy producing its output. Changes to data, such as a category cap value, may change an input snapshot without a software policy release. A reversion gets a higher version. Release tests compare effective contracts to fixtures, including code-configured settings. Full policy-content comparisons can leave new-record lookups only after deployed writers record authoritative versions and effective contracts. Exact input, model and question comparison still applies where those fields are relevant to the result.

| Artefact and owner | Compatibility and coverage | Active policy mapping |
| --- | --- | --- |
| Registry judgment, `ObtainFilmQualityJudgment` with the existing Judge | Same film, scoped source/revision evidence and title, exact rendered questions, definition IDs and inference-relevant values, complete coverage and expected model. Ignore category name/caps/weights unless they change the effective request. Recheck full captured film source and vocabulary at acceptance, including membership phantoms. | `FilmQualityJudge` inference v1, Jev 1.14.0, evidence policy, state/criteria templates, native probability contract and existing 512 KiB admission limit. |
| Registry assessment, `AssessInitialFilmQualities` | Exact judgment ID, category membership and captured relevant definitions/categories, selection version and source freshness snapshot. Derive selected IDs from ranked decisions and retain distinct freshness inputs. Cap-only change resolves the same judgment first and recomputes selection. | Selection v1, inclusive 0.60, support descending with ID tie-break, category cap. Weights remain outside membership. Registry owns the separate initial application eligibility. |
| Ratings journal judgment, `ObtainJournalJudgment` | Same rating revision, exact note/evidence state, rendered reaction and question IDs, required definitions and complete coverage under the active model/policy. Journal wire IDs include rating ID. Keep exact IDs and run the journal check when a resubmission has changed notes, including when profile evidence remains compatible. | `JournalEvidenceJudge` inference v2, Jev 1.14.0, state/templates, definition and reaction rendering, 560-pair cap and complete native result contract. |
| Ratings profile evidence judgment, `ObtainProfileJudgments` | Same rating film lineage and owner, exact published profile revision ID, expected reaction and model, exact question ID and definition/rendered content. For each eligible quality require its complete applicable question group. A different published revision is a different dependency even with identical text. Reuse across rating revisions is safe with this key and retained origins. | `ProfileEvidenceJudge` inference v1, Jev 1.14.0, state/templates and native result contract. |
| Ratings combined assessment, `AssessRatingQualities` | Exact rating revision, definition basis and captured values, profile revision or absence, full per-question batch references and composition version. Record journal precedence, eligibility and determinations, including distinct states for skipped, no applicable evidence and validated negative results. A fully resolved journal has no Profile dependency. | Composition v1, journal/profile 0.80 support and 0.60 competition, preference ordering, journal execution fallback and Profile eligibility under `AssessRatingQualities` with deterministic interpretation by `InterpretQualityEvidence`. Keep existing reaction mapping separate from score magnitudes. |
| Ratings accepted score set, `Rating#accept_quality_set!` and `RatingQualityScores` | Exact compatible assessment and scoring version under expected head/latest rating and freshness checks. A scoring-only change needs no new judgment or assessment when those dependencies remain compatible. | Scoring v1, baselines 2/1/−1/−2, explicit ±5 with exception and ruled-out rules, praised execution 3, criticised execution 0, profile reinforcement ±3 or 0. The contributing evidence alone defines score_source. |
| Profile inference, `ObtainTasteProfileInference` with `TasteProfileSpecialist` | Same owner, inference version, current relevant journal evidence and required model/effective inference contract. Compare evidence by film, note content and relevant film context. Rating IDs and any earlier basis inference identify actual production inputs. | Specialist inference v2, `gpt-6.1-terra`, Responses, low effort, 3,200 output tokens, 4,000,000-byte limit, existing prompt/schema, deferred binding, disabled truncation and `store: false`. Enforce narrative and summary limits (6,000 and 500), empty-result consistency, ordered unique anchors, eligible IDs, exact unique quotes and two distinct films per conclusion. A changed inference policy rebuilds without prior conclusions. |
| Profile projection, `BuildTasteProfileSynthesis` | Equivalent journal evidence and a resolved inference, or insufficient evidence with no inference. | Processing v1 formats claims and summaries, maps journal IDs and projects character offsets or clearing in memory. |
| Published Profile revision, `PublishTasteProfile` and `TasteProfile#publish_revision!` | Publication projection, applicable active policy versions and live evidence, sufficient accepted coverage and no duplicate or regression. | Existing publication semantics and same-owner request/job effect. Split a business policy version when an independently changing acceptance rule affects accepted outcomes. |

[Registry policy](../app/services/registry/quality_management/assign_initial_film_qualities/film_quality_judge.rb) · [Journal policy](../app/services/ratings/quality_scoring/score_rating_qualities/journal_evidence_questions_v2.json) · [Profile evidence policy](../app/services/ratings/quality_scoring/score_rating_qualities/profile_evidence_questions_v1.json) · [Interpretation](../app/services/ratings/quality_scoring/score_rating_qualities/interpret_quality_evidence.rb) · [Scoring](../app/models/ratings/rating_quality_scores.rb) · [Profile specialist](../app/services/ratings/taste_profiling/refresh_taste_profile/taste_profile_specialist.rb)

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
| Ratings `ScoreRatingQualities.call` from submission, reassessment or reconciliation | Current rating ID and optional native context. Serialise by rating and check active ownership. | Capture the current Registry set, definitions, published Profile and expected head. Supply checks to assessment, pass the result to acceptance and return the accepted set or domain outcome. |
| `ObtainJournalJudgment` from assessment | Rating revision, notes, reaction and applicable rendered question scope. Owns journal judgment compatibility. | Same rating and exact rendered evidence/model/questions and inference version. Require complete contract coverage. Native `JournalEvidenceJudge` fills missing judgment work. Independently returns a persisted journal `RatingQualityJudgment`. |
| `ObtainProfileJudgments` from assessment | Rating film lineage, published Profile revision, reaction and eligible definition groups. Owns profile judgment compatibility. | Same owner and lineage, exact published revision, rendered inputs/model/questions and inference version. Return complete per-quality groups with batch origins. Native `ProfileEvidenceJudge` answers missing groups and each new batch commits independently as a profile `RatingQualityJudgment`. |
| `AssessRatingQualities` from scoring | Rating, captured definition basis, optional published revision and composition policy. Owns journal precedence, profile eligibility and composition. | Resolve journal first where applicable, interpret it, then pass unresolved eligible groups to the profile check. Match exact dependencies including relevant skipped/absent evidence, current Registry set and definitions and composition version. Validate coverage and lineage, then persist and return `RatingQualityAssessment` independently. |
| `AcceptRatingQualityScores` from scoring | Assessment, captured head and Registry basis and scoring policy. Owns score-set acceptance. | Recheck active owner, latest rating, current head, relevant current Profile, applicable versions and live Registry basis. The rating model enforces mutation and uses `RatingQualityScores` for member calculation. Write `RatingQualitySet`, scores and head together. Compatible re-entry can return the current set. |
| Profile `RefreshTasteProfile.call` from refresh job | Authorised user ID and execution context. Coordinates evidence, inference, processing and publication for every trigger. The job retains its manual authorisation and evidence-request handling. No trigger-specific compatibility shortcut. | Capture current journals and revision. Skip only when both are absent. Acknowledgement remains at the existing job/request boundary after successful publication or a valid no-op. Return `TasteProfileRevision` when present. |
| `JournalEvidence` from refresh and publication | Active owner, and prior captured notes when a comparison is needed. Owns journal selection, evidence equivalence and freshness projections. | Query current noted ratings plus film context. Return exact evidence, substantive comparison and retained-note mapping using `NoteComparison`. Join evidence under the existing owner/transaction rules. Persist evidence provenance on consuming results, with no separate evidence table. |
| `ObtainTasteProfileInference` from refresh | Owner and journal evidence. Choose any incremental context from the owner’s eligible inference history. | Resolve a compatible `TasteProfileInference` by evidence, owner and inference policy. The existing native Agent supplies the complete model result on a miss. Enforce the full specialist contract, independently persist the inference with exact production evidence and incremental basis, and return it. |
| `BuildTasteProfileSynthesis` from refresh | Inference or explicit deterministic clearing case, supplied citation evidence and processing policy. | Project formatted text, remapped IDs and annotation offsets or an empty result in memory. Return the fields and processing version to refresh. |
| `PublishTasteProfile` from refresh | Publication projection, captured publication context and applicable policy versions. | Recheck owner, live evidence, policy and latest accepted coverage under lock. Use the Profile model to publish immutable `TasteProfileRevision`, with request and enqueue in the same transaction. Replay returns an existing equivalent revision without enqueueing again. |

### Judgment and assessment records

- **Registry judgment.** Search by film, inference version and model, then compare exact inputs in ID order. The oldest compatible batch wins. A short film lock serialises the second lookup and insert after inference. Save model, version and probabilities once. Store source identity, exact state and questions, and the ordered inference definitions. Definition text overlaps rendered criteria so compatibility, vocabulary checks and export can read structured fields without parsing prompts. State holds the paragraphs once. Provenance adds the other Wikipedia attribution and licence fields, call correlation, timing, size limit and usage. GoodJob owns technical failures.
- **Registry assessment.** Require the immutable judgment. Retain `film_id` for composite foreign keys from assessment to judgment and set to assessment. This enforces one film across the chain without a trigger. Index candidates by judgment, selection version and ID. Persist one threshold, category snapshot and ranked decisions with quality, category and reason. Require integer quality and category IDs, positive integer ranks and one of `selected`, `category_ceiling` or `below_threshold` before persistence. Derive selected IDs from reasons and read support through the judgment. TMDB metadata freezes the remaining freshness input. Only changed Wikipedia metadata needs an override when selection reuses a judgment. No request placeholder, complete-status flag, copied probabilities, policy object or response archive. Acceptance time and policy belong to each generated set. Its members materialise the authoritative catalogue for indexed reads, including observed membership without upstream work.
- **Ratings.** Use one immutable `RatingQualityJudgment` table with a checked journal/profile discriminator because both are validated probability batches with the same storage responsibility. Reference the origin rating and its rating film with a same-lineage composite FK, and the published Profile revision for profile kind. Index journal lookups by origin rating/kind/version and profile lookups by rating film/revision/kind/version. Store exact question IDs, rendered scope and normalized result map, native model and original correlation. The origin rating is an immutable source for journal text. The revision is the source for profile text. Protect any necessary mutable definition snapshot with the originating questions. Check kind-specific fields, total coverage, finite probabilities, lineage and owner. Persist batches after each successful call under short owner/lineage checks. No separate answer table is needed for the bounded batches. For each compatible quality group, take all required answers from the oldest compatible batch containing that complete group. Resolve only missing groups. Store a stable question-to-batch mapping with the original result IDs in the combined assessment. Validate every reference against same-lineage batches, and use scalar FKs for journal batch and profile revision. Profile dependencies can use a normalized join if measured access or deletion requires one. Start with an immutable JSON map validated at write time with no independent batch deletion; all maps and batches share the same deletion root. Add `(rating_id, composition_policy_version, id)` for assessment candidates and compare exact dependency map and definition basis under the short write lock.
- **Historical admission.** The existence of an observed set, unknown versions or missing batches creates no work. Ordinary eligible operations resolve current inputs and may incur fresh inference once. Observation performs no inference.

Example: journal batch 11 commits, then profile fails. Retry reuses 11. Profile batch 12 covers quality A, and a later journal revision leaves A and B unresolved. The new journal gets its own batch with the new rating ID. If the same published profile and reaction apply, reuse A from 12 and request B alone. The new assessment records A’s origin 12 and B’s distinct batch. A composition failure can repeat from both committed dependencies. No assessment-based response extraction is needed for new shapes. When a new Profile revision arrives, reuse compatible journal data and resolve profile coverage for the new revision only.

### Profile inference, synthesis and publication

**Capture and compare.** `RefreshTasteProfile` uses `JournalEvidence` to capture the current journals. Keep the full evidence snapshot on each inference, including unchanged notes and their historical context. This intentional repetition preserves independent compatibility, citation provenance and reconstruction under the viewer’s deletion lifecycle. Reuse `NoteComparison` for per-film text comparison and retained-note mapping. Journal text changes request work. On every invocation with sufficient evidence the inference operation compares by film, exact note text and relevant context (title, source evidence and source revision). Exclude rating IDs and release dates from this semantic comparison and retain the exact IDs in provenance. Preserve the distinct publication freshness check against live evidence, including source context. A change to Wikipedia evidence alone schedules nothing. The next invocation considers that change even if every journal is identical. Include changed film context in incremental requests. A material context change during processing can make the candidate stale.

**Resolve the inference.** `ObtainTasteProfileInference` searches the viewer’s `taste_profile_inferences` in stable ID order for equivalent evidence under the active model and policy. Reuse a full match regardless of publication. Index candidates by `(taste_profile_id, inference_policy_version, id)`. On a miss, rank same-policy candidates by count of continuously covered films, unchanged texts, fewest extra inputs and finally newest ID. Count a film only if its source still matches, the journal has never been withdrawn since that input and the current submission is at least as recent. Require the current minimum of continuous films (two under v2) and a nonblank narrative on the selected basis. This prevents an old partial match from bridging loss of sufficient coverage. A complete equivalent input can still reuse its result.

**Incremental inputs.** Originally a published narrative and formatted claims supplied context, and offsets were sliced back into quotes. The narrative is unchanged through publication. Now read it and the conclusions from the earlier inference, trim claim and explanation edges and group distinct original quotes by journal. Use the recorded evidence to map previous and current IDs, identify retained quotes, include retained supporting text and supply changed, removed and uncited notes with relevant source context. Neither summary nor publication offsets enter the request. Store the actual earlier `basis_inference_id` and changes only when used. This optional composite key points to an earlier inference under the same Profile.

**Permanent policy rule.** With 20 journals under v2 and one addition, v2 can extend compatible conclusions even after a publication failure. A v3 invocation starts with all 21, or all 20 if no journal was added. A subsequent v3 increment can extend that baseline. The absence of compatible inference after migration takes the same path. A processing-only change reuses compatible inference. No policy or dependency change schedules work.

**Evidence policy and provenance.** `JournalEvidence.sufficient?` applies the versioned minimum to current journals. Keep the array and publication shape checks and same-owner foreign keys independent of this number. Use the recorded processing version with no inference to identify deterministic clearing. A generated empty result still references its inference. Neither origin can be inferred from the length of an observed revision’s journal list. Reconciliation can revisit superseded inference for clearing and check current evidence for a missing baseline. Historical rows stay unchanged.

**Validity before commit.** The specialist and inference operation enforce native schema, integrity and usage, consistent empty or populated results, narrative and single-line summary limits, nonblank conclusions, unique ordered non-overlapping anchors, eligible rating IDs and exact unique quotes supported by at least two distinct films per conclusion. An invalid conclusion or citation is a domain rejection. Technical failures remain operational. Neither creates a successful inference. Commit the complete result with exact evidence, effective policy, model and available provenance after checking for a concurrent winner. A valid generated no-pattern result has inference lineage.

**Synthesis inventory and decision.** The maintainer approved a non-persistent `BuildTasteProfileSynthesis`. It verifies that inference and supplied evidence fit the projection, then applies processing v1. Publication is the only consumer of every output below. Each transformation is deterministic, cheap to repeat after failure and costs no inference.

| Input | Publication output | Independent value |
| --- | --- | --- |
| Narrative and conclusion anchors | Unchanged narrative and character end positions | Positions locate annotations in the published text. No new narrative judgment. |
| Claims and explanations | Trimmed display text | Whitespace only. Original conclusions remain on inference. |
| Summary | Trimmed preview | No new summary. Store the accepted preview once on the revision. |
| Eligible citation IDs and equivalent journals | Map to supplied IDs and retain compact journal references | Projection for this publication only. Original quotes and input IDs stay on inference. |
| Exact quotes and journal text | Deduplicated citation ranges with character start and exclusive end | Reproducible coordinates. Inference already established unique matches. |
| Below the applicable minimum | Empty fields, no annotations and no inference | A deterministic clearing becomes meaningful when accepted as a revision. |

Registry selection and Ratings evidence composition make independently useful decisions. Profile processing has a versioned formatting rule but makes no comparable interpretation decision. Persisting it would add storage and recovery dependencies without saving consequential work. Folding it into publication would put character mapping and formatting alongside lock and transaction management. Keep the operation separate and recompute on retry.

**Business acceptance.** `PublishTasteProfile` rechecks the active owner, live journal evidence, original references, inference ownership and existence, active versions and current coverage under lock. Return an equivalent current revision without enqueueing. Reject stale or competing coverage. When advancing, publish through `TasteProfile#publish_revision!` and commit revision, scoring request and enqueue together. Store accepted fields, compact journal references, processing version and direct same-owner inference link when present. Preserve superseded revisions. No separate synthesis table or approval flag is needed.

**Replay example.** Inference 31 used rating 101 and revision 11 cited it. Identical replacement 102 leaves all relevant inputs unchanged. Any refresh resolves 31 and projects against 102, yet publication keeps 11 and its original citation to 101. The new rating’s own scoring contract still applies. A processing version change can publish revision 12 from 31 without another model call. If enqueue fails, 11 stays current and 31 survives. Even without any prior publication, an added journal can extend 31 on the next eligible invocation.

[Journal evidence](../app/services/ratings/taste_profiling/refresh_taste_profile/journal_evidence.rb) · [Inference contract](../app/services/ratings/taste_profiling/refresh_taste_profile/obtain_taste_profile_inference.rb) · [Projection](../app/services/ratings/taste_profiling/refresh_taste_profile/build_taste_profile_synthesis.rb) · [Publication](../app/services/ratings/taste_profiling/refresh_taste_profile/publish_taste_profile.rb) · [Recovery tests](../test/services/ratings/taste_profiling/profile_artefacts_test.rb)

## Transactions, concurrency and account lifecycle

There is no write transaction around model I/O. Provider success before a failed result insert can require another call. For parallel production, preserve the existing GoodJob and Ratings advisory controls, and use short owner-locked compare/insert at the artefact boundary so equivalent finishers converge on one stored winner. No exactly-once provider guarantee. Reject incompatible or stale publications under the owning lock without losing prior accepted history. A genuine duplicate publication observes the existing accepted revision and does not enqueue again. Caller-visible supersession still uses the existing owning failure where applicable.

Ratings serialises per rating outside the write transaction. Acceptance locks the active owner, rating film and rating in submission order, then holds a shared film lock and protects the vocabulary from changes. It reloads the candidate through the rating and compares the current Registry head, live definition values and applicable versions. If qualities remain unresolved, the published revision, including absence, must still match. A newer publication leaves its own pending request. A journal-only candidate is independent of that revision. Compatible head re-entry verifies membership. An intervening incompatible head prevents publication. [Transaction conventions](architecture_brief.md#transactions-locks-and-freshness)

Private batches, unaccepted assessments, sets and inferences must cascade through rating film/rating or taste profile to the active identity. Both ordinary deletion and `ReplayAccountDeletions` call the owning destruction path. Prove head FKs, same-owner dependency links and unpublished artefacts do not block deletion. Owner removal while inference runs must prevent insert; lock/re-read and enforce FKs rather than trusting a loaded record. Test account deletion and replay after migrations against a restored representative snapshot, with another account’s data intact. Registry retains its catalogue restrictions and Wikipedia provenance/licensing. Never expose private payloads in errors, traces, GoodJob arguments or new public/admin paths. Use existing authorized readers and intent-oriented `ActivityMonitoring`. Count native inference on actual dispatch only. [Replay](../app/services/identity/account_administration/replay_account_deletions.rb) · [Identity destruction](../app/models/identity/user.rb) · [User scoring delivery](../app/jobs/ratings/score_rating_qualities_for_user_job.rb)

## Business ownership and authoritative reads

Business entities provide stable ownership for artefacts produced on their behalf. Exact upstream links preserve lineage even when one inference contributes to multiple publications, or one assessment supports score sets under multiple business policies. Registry’s film anchors its judgments, assessments and accepted sets. Ratings’ rating and rating-film lineage anchor its evidence, assessments and score sets. Film Analysis applies the same principle to its film or cut and records exact approved versions for accepted knowledge and publications. Each domain owns its relational structure.

The viewer’s `TasteProfile` owns its inferences and revisions. Establish that identity to persist useful first inference work. If processing fails, retain the parent and inference. An eligible later execution can resolve that inference, recompute the projection and publish the first revision. Ensure the Home, Profile and Ratings readers determine availability from the authoritative revision. An initially empty, unchanged Profile creates no records. Same-owner foreign keys protect lineage, and owner deletion and restore replay cover published and unpublished artefacts. An existing accepted revision stays authoritative until a replacement goes through publication. The existing parent and revision association express this lifecycle without a staging entity, execution parent or extra state.

## Work management and recovery

The [work management specification](ai_artefact_implementation_plan.md#35-work-management-and-recovery) distinguishes five responsibilities. Domain requests record outstanding obligations where needed. GoodJob schedules work and tracks its attempts. Default to one job per independently retryable operation, including work admitted in bulk. A technical failure fails that job. Domain requests retain their own completion and supersession rules. Producers own compatibility and persistence. The domain accepts and supersedes business results. ActivityMonitoring reports semantic outcomes and correlation.

| Capability | Admission and completion | Recovery through existing entry points |
| --- | --- | --- |
| Registry initial assignment | Discovery or operator scheduling submits one `film_id:` per job. The synchronous loaders retain their budgets and result contracts. Acceptance commits selected membership. Zero matches leave the completed assessment unapplied, with existing warnings. | Retry through the assignment job or operator path. Resolve compatible judgment and assessment independently. Existing initial-only admission still applies. |
| Ratings scoring | A saved rating, existing viewer scoring request, or authorised policy reconciliation admits applicable scoring. Accept the coherent set or finish with a valid no-op. Derive the viewer from the revision’s Profile when upserting the viewer request. Visit current ratings while the target is pending and acknowledge only that target after completion. | Keep pending requests, job concurrency and rating freshness. If a Profile judgment or score write fails, retry through the existing job path and reuse earlier committed evidence or assessment. |
| Glutton Profile refresh | Changed journals create or supersede a `TasteProfileRefreshRequest` generation. Scheduled dispatch, authorised manual refresh and explicit reconciliation use the existing job. Policy-only reconciliation uses GoodJob and does not create a journal request. Acknowledge only the captured generation after publication or a valid no-op. | If processing fails after inference, GoodJob records the failed attempt and ActivityMonitoring provides visibility. The journal request remains outstanding. A later eligible dispatched execution reuses the inference. Preserve generation-specific acknowledgement and release the processing marker as today. Policy-only failures recover through GoodJob or the authorised reconciliation or operator entry point. |

Persisting upstream work or finding a missing downstream artefact does not dispatch anything. Keep explicit external triggers, business effects at acceptance, and the existing task, job and request entry points. Verify failure, recovery and supersession through those entry points. [Profile refresh job](../app/jobs/ratings/refresh_taste_profile_job.rb) · [Scheduled dispatch](../app/services/ratings/taste_profiling/dispatch_pending_profile_refreshes.rb) · [Refresh request](../app/models/ratings/taste_profile_refresh_request.rb) · [User scoring job](../app/jobs/ratings/score_rating_qualities_for_user_job.rb)

## Retirement decisions for Ratings and Profile

**4C Ratings decision.** Keep every submitted rating, journal, accepted group, ordered comparison boundary and member identity. Audit both historical formats using the precedence of actual decisions. Correct only unambiguous sources. Stop on unresolved provenance or external dependencies. Reuse applied assessment IDs as observed set identities, advance the sequence and preserve the highest applied ID per rating. Remove old processing and membership owner links after independent checks and explicit release approval. Preserve published Profiles, account deletion, GoodJob and Foundation history. [Runbook and independent controls](operations/ratings_scoring_cutover.md)

**4D Glutton Profile.** Before 4D, publication depended on the original synthesis for summary and evidence, and admission inspected its captured prompt. The maintainer chose the same historical boundary as Registry and Ratings. Keep the business artefact, then retire the processing records once equivalence and recovery are proven. Every revision retains ownership, ID, order, timestamps, narrative, annotations and offsets. Store nullable `summary` directly. An absent summary keeps the Home first-paragraph fallback. An empty summary stays empty. Ordered `journal_references` hold rating and film IDs, captured title and release date. Resolve the exact journal by original rating ID under the viewer, never the latest submission. Retain a single representation across publication dates.

**Local dependency inventory.** All 35 syntheses linked to publications and all 183 journal references matched the original viewer, film and text. All comparison notes were derivable in order. Twenty-seven summaries were missing. Scoring and feedback continue to reference unchanged revision IDs. Old prompt versions, raw bodies, previous source context and duplicate journal text provide no required display or comparison information. Do not project them or invent versions for observations. New revisions record the processing version and reference the same-Profile inference when applicable. A generated no-pattern result retains its inference. A clearing result has a processing version and no inference. [Detailed release gates](operations/profile_cutover.md)

#### Historical observation and retirement

```mermaid
flowchart TD
    A["Drained 4C state and verified restore"] --> B["Observe summary and ordered journal references"]
    B --> C{"Original links, viewer content, offsets, scores and jobs match?"}
    C -->|No| Stop["Hold clients and investigate or restore"]
    C -->|Yes| D{"Retirement authorised?"}
    D -->|No| Hold["Keep both projections isolated"]
    D -->|Yes| E["Drop legacy synthesis table, links and duplicate notes"]
    E --> F{"Independent reads and delivery checks pass?"}
    F -->|No| Stop
    F -->|Yes| G["Published history stays authoritative"]
    G -. "Next eligible external trigger only" .-> H["Resolve a clean baseline or clear deterministically"]
```

## Migration and release sequence

The 4B–4D sequence records completed one-time gates. The estimates, rollback conditions and approval requirements below describe the original design. Use the linked production outcomes above for verified results. No retirement remains pending.

Rails replays migrations and schema dumps are disabled. Check actual PostgreSQL catalogue constraints and row counts in the owning slice before sizing locks or validating a backfill. Inspect pending/retrying jobs by class and argument shape, without printing private content. Prefer bounded transactions for baseline creation and index/constraint validation. Add nullable columns and FK targets first, populate under a stable writer window, verify, then enforce required keys. Migration code uses SQL or migration-local storage declarations and cannot call Rails domain operations or jobs. No automatic reconciliation or inference.

4B and 4C change authority and uniqueness. Old web/worker writers can omit the new member links and old readers can see duplicate history as current, so a mixed-writer release of the new shape is unsafe. 4D changes published shapes an old reader cannot interpret. Each slice’s code remains independently mergeable only with a verified cutover plan. Existing CI-gated auto-deploy means enabling migrations on merge without coordinating both services is unsafe. Follow the [shared coordinated release procedure](development.md#coordinated-incompatible-releases) and the owning slice’s controls. If the representative rehearsal cannot fit the approved window, split expand/backfill/cutover/contract into separately reviewed units within the slice, using a read-compatible bridge. [Glutton deployment workflow](development.md) · [Hosted verification](operations/third_party_services.md#production-deployment-validation)

| Slice | Changes and preservation checks | Release and rollback |
| --- | --- | --- |
| **4B Registry** | Observe only actual links, including manual and mixed origins. Check exact identities, timestamps, heads, absences and original processing rows before retirement. Compare again after removing member origins and old assessments. Check admin, Ratings, recommendations and export. | Drain `film_ids:` before `film_id:`. Follow the [two gates](operations/registry_attribution_cutover.md#execution-and-verification). No old build on the final schema. Hold for forward repair or tested recovery. |
| **4C Ratings** | Rehearse the [two gates](operations/ratings_scoring_cutover.md) on an isolated local restore. Compare all groups, scores, corrected sources, timestamps, current heads, activity and recommendation readers twice. Preserve existing job arguments and conditional acknowledgement. | Isolate incompatible clients before merge. Hold through both gates. Use forward repair or a verified restore, matching old clients and deletion replay. |
| **4D Profile** | Observe accepted fields and compare original processing links. Detach only after approval. Verify exact Profile revision IDs, historical journal references, summaries, citation slices, latest heads and pending request states twice. Keep `RefreshTasteProfileJob(user_id, manual:)`, dispatcher and existing user job arguments under the new scoring name. Deterministic clearing and valid generated no-pattern remain distinguishable. Test owner deletion with only an unpublished inference, and retry with a pending publication. | Drain readers and writers. Require a verified recovery copy and a fallback capable of reading all retained history or hold and roll forward. |
| **4E Closeout** | Verify combined workload regressions, concurrency, queued old payloads, restore replay and privacy. Confirm no historical or downstream accounting regressions. Search for obsolete readers and remove only superseded active plumbing. Account for every remaining processing dependency and duplicate key. Verify the required diagrams per workload. No automatic data sweep or destructive migration in closeout. | Rehearse cross-slice rollback and confirm production verification requirements before any release. Stubs are the required proof. If a future approved release needs live verification, agree budget/fixtures and use a bounded ordinary operation after matching live SHAs are verified. |

Each slice checks schema flags, representative row equality, mismatched composite FKs, orphan and duplicate detection, chosen current heads, and retrying the baseline migration on a copy. Verify business equivalence and recovery before any approved retirement. Retain valid new work. Do not down-migrate by deleting accepted or unaccepted content introduced after cutover. Render health and one completed worker job are separate checks. Include release baselines for size, locking time and old payload inventory as review evidence in each owning PR.

## Complexity and removal

- Keep native RubyLLM Judge/Agent configuration and the existing technical response compatibility boundary. `ObtainFilmQualityJudgment` owns one independently useful output. Ratings adds persistence at the existing evidence checks. No generic interface or session framework is needed. Keep `AssignInitialFilmQualities`, `ScoreRatingQualities` and `RefreshTasteProfile` as their owning orchestrators. Extract the acceptance coordination from each orchestrator and retain aggregate mutation methods. The new acceptance services earn their place through locking, eligibility and transaction coordination.
- Ratings 4C removes session collection, response copies and cross-assessment answer extraction. Checks use native calls and committed judgments. Interpretation validates coverage and exact origins. Scoring remains a separate deterministic policy.
- Registry and Ratings can share conventions while their models stay independent. Registry preserves manual memberships and initial-only admission. Ratings has a private rating lineage, profile chronology and a separate scoring policy. Profile uses revisions with known publication order and needs no quality-set model. Project annotations on demand from the validated inference. The accepted revision records the processing version and references the inference directly when used.
- Film Analysis can later accept a validated film/cut-scoped submission from a human, Codex-assisted specialist, RubyLLM or a deterministic operation. Read exact approved dependency IDs, hold review findings and approvals against exact submissions or plans, and distinguish accepted knowledge from published brief. A render-only fix can reuse the reviewed knowledge revision. Define scheduling, retention and licensing in Increment 7. Private journals stay outside that pipeline.

## Review decisions and verification

| Decision | Evidence required in later slices |
| --- | --- |
| **D1** meaningful artefacts | 4B selection failure and 4C second-call failure leave validated batches. 4D rejects invalid citations before insert. A later projection failure preserves valid inference. Malformed responses cannot be reused. No-provider paths create no inference rows. |
| **D2** compatible ownership | Stub dispatch counts for identical attempts, independent inference/selection/composition/scoring/processing changes, profile revision and rating revision changes, partial coverage, unknown legacy versions, and same-user and foreign-user isolation. Repeat under concurrent workers and verify deterministic origins. |
| **D3** acceptance and history | Whole-set replacements, current/empty/unapplied/superseded permutations, same-assessment different-scoring versions, head conflicts and stale catalogue/rating/profile inputs. Check actual catalogue, recommendation, preference and activity consumers against migrated fixtures. Profile publication cannot regress the head or enqueue twice. |
| **D4** transaction and operational boundaries | Inject errors at each insert and application/enqueue step. Prove upstream commits survive and accepted state stays coherent. Exercise account deletion and restore replay with unaccepted and historical private artefacts. Check provider stub wire shapes, zero native retry, metadata-only spans and usage attribution. |
| **D5** Film Analysis portability | Review future submission → exact review/approval → accepted knowledge → published brief against the revised proposal. Demonstrate the render-only correction scenario without adding runtime infrastructure. |

Existing evidence includes [Registry assignment and rollback](../test/services/registry/quality_management/assign_initial_film_qualities_test.rb), [Registry concurrency](../test/services/registry/quality_management/quality_assignment_concurrency_test.rb), [catalogue migration](../test/migrations/film_quality_catalogue_migration_test.rb), [Ratings scoring](../test/services/ratings/quality_scoring/score_rating_qualities_test.rb), [failed profile judgment](../test/services/ratings/quality_scoring/score_rating_qualities_persistence_test.rb), [Ratings reconciliation](../test/tasks/ratings_reconciliation_test.rb), [Profile publication](../test/services/ratings/taste_profiling/refresh_taste_profile_test.rb) and [Identity deletion replay](../test/services/identity/account_administration/account_deletion_log_test.rb). Tests define current behavior and regression targets. Later tests use the configured provider boundary and normal job/model entry points.

### Compatibility and recovery scenarios

Every production scenario starts via an eligible job, operator or ordinary application request. Reconciliation applies only to the explicitly authorised scope. A current read returns existing authority while any requested work is pending.

| Scenario | Registry attribution | Ratings scoring | Glutton Profile |
| --- | --- | --- | --- |
| Unchanged inputs and policies | Initial assignment is ineligible once assigned. An eligible retry of an unapplied assessment reuses its batch and selection. Zero selected qualities remain unapplied. | Every admitted replay resolves compatible judgments and assessment and returns equivalent scores. | After a processing baseline exists, all refresh paths keep the compatible inference and revision after an identical journal resubmission. Zero dispatches, writes of new artefacts or user scoring enqueues. |
| Relevant evidence changes | For an unassigned film a changed source or relevant question definition can require a fresh judgment. A category-cap-only snapshot change requires selection only. | Changed notes on a new rating revision require its applicable journal judgment. A new published Profile affects eligible unresolved questions. Reuse unaffected coverage within the same lineage. | Changed journal evidence can require incremental inference, with retained citation mapping. Insufficient evidence clears deterministically when needed. |
| Inference policy changes | For otherwise eligible films, obtain new judgments under the new version and assess before acceptance. | Refresh only the affected, applicable journal or Profile batches. Recompose and accept under active policies. | Rebuild with the active inference policy when applicable and sufficient evidence exists. Validate and publish if eligible. |
| Interpretation policy changes | Reuse a compatible batch and rerun deterministic selection on an unassigned film. | Reuse covered judgments and recompose. If changed precedence opens additional eligible questions, resolve their coverage. | Reuse the compatible inference, including the inference behind the current revision. Reprocess citations and annotations and publish a replacement if eligible. |
| Business policy changes | Initial-only eligibility still gates acceptance. There is no independent changed business policy rollout in 4B. A future separately authorised policy could accept from a compatible assessment where eligible. | Scoring-only reconciliation reuses the assessment and accepts a new set under the new formula. Retain the old set. | Publication follows existing rules in 4D. A future independently changing acceptance policy would validate eligibility from the fresh projection. |
| Failure after a commit | Selection failure retains judgment. Acceptance failure retains both. No partial members or head. | Later profile call or composition failure leaves earlier batches. Write failure leaves the assessment and old scores. | Invalid citations leave no new inference. Projection or publication failure preserves valid inference, the old head and any outstanding request. |
| Duplicate or concurrent execution | One accepted initial set. Competing manual assignment preserves its existing explicit outcome. Artefact insert checks converge on one compatible stored result. | Existing same-rating serialization plus acceptance checks prevent duplicate or regressive sets. Stale ratings and stale relevant Profile revisions lose. | Equivalent replay reuses current publication; conflicting already-covered work is superseded. A changed head can still permit an eligible advance. Only publication enqueues reassessment. |
| Legacy accepted state without independent inference | Observed membership remains without processing evidence. Accepted films keep initial-only admission. An eligible new attempt may incur one fresh call. | Preserve applied contributions and corrected sources. No admission merely for missing batches. An otherwise eligible operation obtains new evidence as applicable. | Historical revisions and citations remain. With sufficient evidence the first eligible refresh starts from all current journals without historical conclusions, including processing-only reconciliation. |

### Review dispositions and remaining checks

| Original finding | Revised disposition |
| --- | --- |
| Published revision incorrectly participates in inference reuse | Match the inference on owner, relevant journal evidence and inference policy. Keep exact basis inference and rating IDs in provenance. Use the publication checks above to prevent stale, duplicate or regressive acceptance. |
| Historical embedded judgments become unavailable for inference reuse at cutover | Accepted trade-off. Preserve accepted business history. Resolve current evidence on independently authorised work. Create new separately persisted judgments only during otherwise eligible work. |
| Outer policy checks can suppress eligible downstream work | Separate admission, stage compatibility and acceptance. Reconciliation can select candidate populations by applicability for inference, interpretation and scoring changes. Jobs resolve the actual dependencies after admission. |
| Broken Film Analysis anchor | Link Film Analysis to the maintained artefact model and the increment’s own workflow design. |

The maintainer approved equivalent journal compatibility through acceptance, the inference artefact name, the stable Profile parent and the work-management boundaries. For any future cutover, confirm constraints, lock ordering and a feasible approved window from representative data. If a bounded cutover is infeasible, seek approval for an independently reviewed staged cutover.

[Reconciliation entry points](assessment_reruns.md#artefact-reconciliation) · [Slice review gates](ai_artefact_implementation_plan.md#9-common-slice-pr-review-checklist)
