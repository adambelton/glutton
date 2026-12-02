# Ratings scoring design

Status: Initial scoring and reassessment after profile publication are implemented. Profile refresh can be run manually. Refresh is configured every 15 minutes in production.  
Owner: Ratings  
Decision dates: 22, 27 and 28 October 2026

This records the agreed scoring direction; notes capture is already implemented. It supersedes earlier brief terminology about separate implicit/explicit scores and mandatory pre-submission profile capture. It does not authorize scoring implementation or prescribe processing infrastructure.

The paths described here are for the individual viewer. [Collective experiential film knowledge](glutton-product-identity.md#film-knowledge-and-personal-preference) is a distinct product purpose for personal observations. Existing rating scores, profile revisions and recommendations use the current personal workflow and accepted Registry inputs. Comparisons, contextual choices and explanations are additional evidence to explore. Existing ratings, quality scores and profiles keep their own meaning and lifecycle. Any use of such evidence, or change to shared inputs, evaluation or reassessment, requires its own design. [Evidence types](product_brief.md#611-experiential-film-knowledge-and-personal-evidence)

## How the pieces fit together

Saving a rating starts two paths. The scoring job assesses that film using the profile already available. When the viewer changes their original notes, a separate refresh can use their history of film notes to update the profile for future assessments.

```mermaid
flowchart TD
    A["Viewer saves a rating and optional notes"] --> B["Assess this rating with JEV"]
    A -- Notes texts changed --> C["Record pending profile refresh"]
    C --> D["Refresh from current notes across films"]
    D --> E["Publish a profile revision when evidence changes"]
    E -- Latest completed profile at job start --> B
    F["Registry's accepted qualities for this film"] --> B
    B --> G["Rating quality evaluation and complete score set"]
    E --> H["Queue reassessment of the viewer's current ratings"]
    H --> G
```

The arrow from the profile revision to scoring supplies an input. The rating job can start while a profile refresh is pending. The refresh uses an LLM to synthesize the viewer's relationship with horror. JEV judges whether the notes or that profile apply to a film quality. Ratings code assigns the points.

| Record | What it represents |
| --- | --- |
| `RatingFilm` | The viewer's relationship to one film. It groups their submitted rating versions. |
| `Rating` | One submitted rating value and the viewer's original comments for that version. |
| `TasteProfileRevision` | An immutable snapshot of the viewer's relationship with horror. It links to a synthesis evaluation that records the source notes. |
| `RatingQualityEval` | The audit record for scoring one rating version. It captures the quality definitions, JEV judgments, and profile revision used. |
| `RatingQuality` | The applied classification and points for one quality. All rows in a score set link to the same evaluation. |

Read [Rating quality assessment](#rating-quality-assessment) for how a rating becomes scores, and [Taste profile and recomputation](#taste-profile-and-recomputation) for how later profile revisions affect them.

## Evidence classifications

Classification applies to a rating quality, not to the shared quality globally.

| Classification | Evidence |
| --- | --- |
| Unexpressed | The overall film rating supplies the baseline. |
| Implicitly expressed | The Glutton Profile supports a judgment about the exact quality, or the notes support a judgment about its execution in this film. |
| Explicitly expressed | The notes directly address the underlying quality. |

| Rating | Unexpressed | Profile reinforces | Direct reinforcement | Direct exception |
| --- | ---: | ---: | ---: | ---: |
| Brilliant | +2 | +3 | +5 | −5 |
| Pretty Good | +1 | +3 | +5 | −5 |
| Not For Me | −1 | −3 | −5 | +5 |
| Garbage | −2 | −3 | −5 | +5 |

A direct judgment about the underlying quality takes precedence. Explicitly ruling a quality out yields zero points. Strong profile evidence can reinforce the rating or yield zero points when it rules out the quality or supports an exception. A clear criticism of film-specific execution yields zero points. Praise of execution in a positively rated film yields +3. Praise of execution in a negatively rated film falls through to the profile or baseline.

## Rating quality assessment

After a rating is submitted or revised, the assessment job uses the latest completed taste profile available when it starts. Each quality gets points based on the accepted judgment and the overall rating value.

### From submission to applied scores

```mermaid
sequenceDiagram
    actor Viewer
    participant Ratings as Ratings submission
    participant Queue as Assessment queue
    participant Job as Rating quality job
    participant JEV
    participant Eval as Rating quality evaluation
    participant Rating as Rating aggregate

    Viewer->>Ratings: Submit or revise a rating
    Ratings->>Ratings: Save the rating version and original notes
    Ratings->>Queue: Enqueue assessment in the same transaction
    Ratings-->>Viewer: Confirm after commit
    Queue->>Job: Run assessment for the saved rating
    Job->>Job: Capture accepted film qualities and latest completed profile
    opt Notes are present
        Job->>JEV: Assess the underlying qualities and their execution in the notes
        JEV-->>Job: Explicit judgments
    end
    opt Profile text and qualities without direct evidence
        Job->>JEV: Check the remaining qualities against the profile
        JEV-->>Job: Implicit judgments
    end
    Job->>Eval: Hand off one completed candidate
    Job->>Rating: Apply the recorded evaluation in the same transaction
    Rating->>Rating: Lock the rating film and check candidate applicability
    Rating->>Rating: If accepted, save the complete score set
```

### Choosing explicit, implicit, or baseline scores

```mermaid
flowchart TD
    A["Save a rating version and its original notes"] --> B["Queue rating quality assessment"]
    B --> C["Load the rating and capture accepted qualities and the latest completed profile"]
    C --> D{"Current rating, accepted qualities, and assessment needed?"}
    D -- No --> E["Skip scoring"]
    D -- Yes --> F{"Any original notes?"}
    F -- Yes --> G["Assess underlying qualities and execution in the notes"]
    F -- No --> H{"Profile text and qualities without direct evidence?"}
    G --> H
    H -- Yes --> I["Ask JEV which remaining qualities the profile supports"]
    I --> J["Use accepted profile judgments and fall back to the baseline"]
    H -- No --> K["Use baseline for qualities without direct evidence"]
    J --> L["Build one evaluation for the complete score set"]
    K --> L
    G -. Provider failure .-> M["Fail the attempt and preserve any applied scores"]
    I -. Provider failure .-> M
```

### Applying a score set

`Rating` decides whether the candidate evaluation can apply and creates the new `RatingQuality` rows. The service records the evaluation and applies the rows in one transaction. Each row keeps its original evaluation link.

```mermaid
flowchart TD
    A["Completed candidate evaluation"] --> B["Lock the rating film"]
    B --> C{"Is the rating version still current?"}
    C -- No --> D["Reject superseded work"]
    C -- Yes --> E{"First applied set or strictly newer profile revision?"}
    E -- No --> F["Keep the applied set"]
    E -- Yes --> G["Save the candidate evaluation and all score rows atomically"]
    G --> H["New set becomes current and earlier sets stay in history"]
    G -. Write failure .-> I["Roll back the new evaluation and score rows"]
```

## Taste profile and recomputation

The taste profile derives exclusively from explicit notes. Rating values, derived quality scores and profile-informed inferences must never feed back into it as user statements. Record pending profile work when a viewer submits or revises a rating with changed notes. The 15-minute GoodJob trigger processes these durable requests in production. Operators can run the same batch from Rails console. Synthesize only when their current explicit notes differ from the evidence used for the last applied profile. Identical replacement text for the same film and changes that cancel within the window require no synthesis. The synthesis payload uses a list of per-film note changes with complete before and after text and the corresponding rating IDs. Initial synthesis presents each current note as an addition. Later refreshes include the previous narrative and all prior claims, with their cited passages and exact matches in the current notes. An edit can preserve the same intent through different wording, and an exact match can change meaning in context. Only current notes can support new citations. If a removal leaves no citable current evidence in the request, include the remaining unchanged notes as context. Clear the applied profile without a provider call when no evidence remains. Baseline and explicit scoring can proceed for each rating, and implicit scores catch up after a new profile is completed.

Synthesis receives the film title and stored Wikipedia paragraphs alongside the viewer's current original notes. Film context helps resolve references. The viewer's notes support the conclusions. The narrative addresses the viewer directly and describes supported reactions, preferences and conditions. It keeps isolated reactions tied to their film and leaves unanswered questions out. The synthesis returns a coherent plain-text narrative and a separate list of conclusions. JEV reads the saved narrative. The published revision stores each standalone conclusion, its position in the narrative, an explanation of how the evidence supports or qualifies it, and citations that identify the source rating version and exact character range. Glutton verifies the quoted passage against the saved notes and derives the range. The synthesis evaluation stores the sent request, received response, and captured source notes. The Account tab uses those positions to link the narrative to the evidence list and the existing rating revision flow. Each claim shows its verified excerpts and can expand the full saved notes with those passages highlighted. The account view resolves the citation to the current rating if its notes exactly match the assessed snapshot. If the text differs, the view labels the saved passage as coming from an earlier rating version until a refresh publishes new evidence. The evaluation retains the assessed rating ID in either case. The tab is initially restricted to superusers and displays only their own profile and pending notes changes. Engineering uses unsupported conclusions as evaluation cases for prompt improvements.

The synthesis adapter keeps the full film context and uses a 4,000,000-byte application cap for serialized input, instructions, and schema. The 100 largest stored film contexts in the development catalogue total about 3.8 MB before notes and request overhead. This is a request size guard, and OpenAI separately enforces the model's input token limit.

Score each rating using the evidence available when it is evaluated. As new evidence becomes available, reevaluate affected scores so they catch up over time. Initial scoring can start as soon as the rating is saved, and the timing of provider work depends on when the product needs the scores. Use the latest completed taste profile available when processing starts. Record the profile version used. Publishing a revision queues reevaluation of the viewer’s current ratings in the same transaction. If the profile changes during initial evaluation, the affected rating still needs to be reevaluated against the newer version.

Profile changes trigger recomputation for qualities without a resolved notes judgment. Those qualities may move between the unexpressed and implicitly expressed classifications as the profile changes. A profile-only change preserves accepted notes judgments, including those about execution, with their notes provenance.

Profile inference uses the viewer’s current taste profile for qualities without a resolved note judgment. This conceptual association does not require a per-quality profile foreign key or a captured pre-submission profile during notes capture. Each viewer has one pending reassessment revision. Older queued jobs skip, and an in-flight job can acknowledge only its captured revision.

### Reassessment after profile publication

Each publication queues a wakeup on the Ratings assessment queue. The worker uses the queued revision ID to skip obsolete work. Each rating assessment captures the current profile when it starts and records that revision on its evaluation. Reassessment jobs for one viewer run serially. A newer publication leaves its own pending request even if an older job is still finishing. Failed work remains pending. After investigating the failure and checking the budget, an operator can enqueue the current pending revision with `Ratings::ReassessRatingQualitiesJob.enqueue!(user_id:, profile_revision_id:)`. Recovery skips ratings already assessed for that revision.

```mermaid
flowchart TD
    A["Publish a new immutable profile revision"] --> B["Replace pending revision and queue a wakeup"]
    B --> P{"Is this still the pending revision?"}
    P -- No --> S["Skip before calling JEV"]
    P -- Yes --> C{"Does the rating have reusable notes evidence?"}
    C -- Yes --> D["Carry forward accepted notes judgments"]
    D --> E["Recheck implicit and baseline qualities against the new profile"]
    C -- No --> F["Run the full assessment including explicit checks"]
    E --> G["Build a complete candidate linked to the new profile revision"]
    F --> G
    G --> H{"Can the candidate apply under the rating film lock?"}
    H -- Yes --> I["Create a new evaluation and new score rows"]
    H -- No --> J["Keep the applied set"]
```

For a Brilliant rating, an explicit score of +5, an implicit score of +3, and a baseline score of +2 can become +5, +2, and +2 when the newer profile no longer supports the implicit judgment. The earlier rows stay linked to their original evaluation. The new evaluation records the source of any carried-forward explicit evidence.

### When the newer assessment finishes first

```mermaid
sequenceDiagram
    participant Initial as Initial rating assessment
    participant Profile as Profile refresh
    participant Refresh as Profile-triggered assessment
    participant Apply as Score application under the rating film lock

    Initial->>Initial: Capture profile revision 1 and start assessment
    Profile->>Profile: Publish profile revision 2
    Profile->>Refresh: Queue reassessment for the same rating
    Refresh->>Refresh: Assess with revision 2
    Refresh->>Apply: Submit the revision 2 candidate first
    Apply-->>Refresh: Apply revision 2 as the first score set
    Initial->>Apply: Submit the revision 1 candidate later
    Apply-->>Initial: Keep the revision 2 score set
```

In this example, the newer assessment produces the full set because the initial assessment has yet to publish. If the initial set applies first, revision 2 can supersede it and the revision 1 scores remain in history.

### Consistency check before profile work

Apply the [AI model services design](ai_model_services_design.md) before implementing taste-profile synthesis or implicit scoring. Compare the proposed roles with Ratings explicit assessment and Registry initial assignment. Record intentional differences in the working task. Profile recomputation must preserve explicit evidence and prevent stale or duplicate contributions.

## Evaluation persistence

Ratings stores completed assessments as immutable RatingQualityEval snapshots tied to a rating version. When a profile revision is captured, the snapshot also records its ID, text, and the implicit assessment evidence. A snapshot contains the saved notes keyed by rating ID, assessed quality definitions by ID, ordered calls with question and result pairs, and decisions that reference the captured rating IDs, qualities and result IDs. RatingQualityEval validates the question and result format and the references in the completed snapshot. The Ratings question template, criteria, cutoff and pair limit come from [evaluate_explicit_qualities_v1.json](../app/services/ratings/quality_scoring/evaluate_explicit_qualities_v1.json). A rating can store up to 8,000 characters of notes. With notes present, Ratings sends one request with five questions per accepted quality. Three concern the underlying quality and two concern execution. If a profile is available, Ratings sends three questions for each unresolved quality. The v1 templates say whether the viewer liked or disliked the film when asking if a quality contributed to that reaction or was an exception to it. Rails uses the exact grade to calculate the baseline. The TypeSafe client enforces the existing 192 KiB request guard and shared per-assessment cost ceiling. The `Ratings::RatingQualityScores` model module defines the default score weights. Rating uses those weights when applying a score set. Historical scores remain stored with the evaluations that produced them. An accepted judgment requires at least 0.80 support and less than 0.60 for each competing judgment in the same group. Evaluations retain the actual threshold, assessment limits and non-secret provider settings alongside the questions, results and returned model. The configured TypeSafe client validates the provider responses before assessment results reach persistence. Each recorded assessment has its own database ID. The workflow that runs an assessment owns any retry policy.

Applying an assessment creates a complete set of RatingQuality rows linked to that evaluation. Each row carries its final score and classification. The latest applied set is current. The assessment service runs provider work before acquiring the rating-film lock. Under the lock, Ratings checks freshness, records the evaluation, and applies scores in one transaction. A candidate can apply if it is the first set or uses a strictly newer profile revision. Ratings without notes can use implicit evidence when a profile is available. With neither evidence source, scoring uses the baseline. Profile-only reassessment reuses notes judgments in the current format. Ordinary reassessment recaptures earlier notes evidence when needed.

Submitting or revising a rating enqueues its ID on `ratings_assessment` in the same PostgreSQL transaction. The viewer can continue once that transaction commits. GoodJob serializes queued executions per rating version. Missing or superseded versions finish without applying scores, and an already applied profile revision skips provider work. Films with no accepted qualities require no evaluation. Provider failures and interrupted executions remain visible as failed jobs without an automatic provider retry because the previous request may already have been billed. An operator can explicitly enqueue a fresh job for a still-current rating after investigating the failure and checking the budget.

The development worker started by `bin/dev` consumes `domain_events` and `ratings_assessment`. Scheduled profile refresh is disabled in development. Existing ratings are reassessed when a new profile revision is published. There is no blanket backfill.

Taste-profile synthesis/updates require an LLM call, with no assumed JEV gate. JEV handles quality judgments against the resulting profile and against original notes. Durable evaluation evidence belongs in the application database. Langfuse can trace the Ratings workflow and provider generation using counts, model, usage and evaluation linkage. Notes text and provider bodies stay out of these traces. Both evaluation models record an assessment result in an immutable `output` snapshot and enforce required fields in the database. Ratings records completed assessments. Registry also records failed provider assessments. Its FilmQuality associations record what applied. FilmQualityEval remains separately owned by Registry; no shared product evaluation table/framework is required.

## Recommendation scoring

Aggregate the user's rating-quality points by quality. Score each eligible recommendation candidate by summing the user's points for its associated qualities. Repeated positive evidence across films raises the matching contribution; negative evidence reduces it. The recommendation card converts this same total to Your Glutton Match when enough rated films support enough of the candidate’s qualities.

Owner clarification, 28 October 2026: qualities and categories have equal **base** treatment initially (category multiplier conceptually 1). There is no additional multiplier for global importance, narrative centrality, category prestige or JEV confidence. This does not replace the rating-strength and evidence-classification rules above; those describe a user's evidence and can produce different contributions. Film-source support probabilities are not preference scores.

System- or user-controlled category weighting is a possible later capability, not an implemented rule or approved control scheme. It must not introduce an assumed subgenre/theme priority now. Film-quality admission and category-specific selection ceilings remain Registry decisions; category weights cannot restore a relevant quality excluded upstream. See [current requirements](film_quality_requirements.md#equal-starting-weights-and-personal-preference).

Reprocessing must replace derived contributions, never accumulate duplicates. Repeated mentions within a rating must not automatically multiply its contribution. Only current applicable scores contribute to current preferences; late processing of superseded inputs must not restore their contributions. The timestamped lifecycle below replaces the earlier conceptual decision to rely solely on highest-ID currentness; current rating replacement derives currentness from the highest rating ID; these proposed lifecycle fields are not implemented.

Evaluate common-quality frequency and unequal numbers of film qualities before deciding on normalization. Revisit ranking normalization when there is more evaluation evidence.

## Historical ratings and quality scores

Owner decision, 27 October 2026:

- Preserve each submitted rating/review and its notes. Replacements take effect immediately on successful submission; record `superseded_at` on the previous version and optionally `superseded_by_id`. No rating `activated_at`, draft review or user commitment step for now. Consider those later only if frequent incremental replacement demonstrates a need.
- For ratings created by submission, the version's start is its persisted submission time (currently creation time); the previous version ends at the same replacement boundary. A historical version applies when its start is at or before `t` and supersession is absent or after `t`. Do not infer currentness merely from the largest ID once explicit validity is implemented.
- Preserve generated rating-quality scores and their association with the rating version that produced them. Taste-profile changes use the replacement/history pattern to produce new derived results without overwriting historical scores or representing unchanged notes as fresh user evidence. A system-generated replacement is not a new user endorsement. Each applied reassessment creates a new evaluation and score rows while retaining earlier sets.
- Submission time and score availability are different when processing is deferred. Recommendation computation must identify which completed score set actually applies; do not pretend newly calculated scores were available at the review's creation. Validity/provenance for completed reassessments and the policy while replacement processing is pending must be settled in that implementation spec. This does not introduce user-facing activation for reviews.
- Recommendations owns persisted recommendation qualities and their calculated score contributions, the recommendation total and scoring-rule version. Computation reads applicable rating qualities and accepted current film-quality associations; historical display uses the saved recommendation result instead of rebuilding it from those domains. Retain source-version references for provenance. New calculations must not overwrite earlier results. Registry owns acceptance of film-quality changes. An independent archive of previous film-quality sets is not required merely to explain these saved scoring results; FilmQualityEval retains Registry judgments independently of accepted associations.
- Qualities have explicit meanings/boundaries for JEV assessment. Preserve the meaning actually assessed in historical explanations through stable concept identities or the minimal required meaning revision/saved content. A mutable name/category reference alone must not silently reinterpret old scores. This does not require storing every former film-quality set.

The podcast/profile/review comparison is a consumer of these histories, not part of standalone film analysis. Use actual engine scores and explain their calculated positive/negative contributions. Comparing new notes with the earlier expectation must not recompute that earlier expectation against the updated profile.

Currentness still uses the highest Rating ID. Submission and replacement save the rating and notes. Applying an evaluation creates its quality scores. Existing ratings can receive scores once evaluated. Earlier superseded ratings retain their original submissions and notes. Explicit supersession timestamps remain planned.

## Source refresh and accepted quality changes

Owner direction, 28 October 2026: a Wikipedia/source refresh alone does not trigger new rating-quality scoring. A deliberate change to the accepted qualities associated with a film should trigger reassessment. Score application uses the quality IDs captured in its evaluation. Reassessment delivery remains future work. Definition/meaning changes can also require affected reassessment of direct evidence; category-only grouping edits do not.

Ratings owns replacing its affected current derived contributions and retains prior historical score sets; Recommendations owns its saved contributions and subsequent recalculation. Preserve original rating values and notes, avoid duplicate contributions and stale result replacement, and distinguish pending from completed outputs. Exact affected-input selection, acceptance and domain-event contracts remain for separately scoped tasks. No publisher/subscriber or scoring implementation is added by this documentation update.

Historical rating/recommendation quality records capture which qualities contributed and how. They should remain intelligible without independently reconstructing a historical film analysis or association set. Registry retains evaluation evidence separately from accepted associations; source purge and manual-edit provenance remain separately scoped in [film-quality requirements](film_quality_requirements.md#historical-score-records).

## Notes capture boundary

Ratings saves original notes atomically with the rating version, even when the film has no accepted qualities. The assessment records the source rating IDs for explicit judgments. Profile synthesis reads original notes from current rating versions across films.
