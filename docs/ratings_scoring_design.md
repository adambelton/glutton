# Ratings scoring design

Status: Slice 4C [deployed and verified](operations/ratings_scoring_cutover.md#production-outcome). Slice 4D separates validated Profile inference, in-memory synthesis and accepted publication. Its [production cutover](operations/profile_cutover.md#production-outcome) is complete. Production dispatches pending refreshes every 15 minutes. Superusers can request their own refresh.
Owner: Ratings  
Decision dates: 22, 27 and 28 October 2026

This records how Ratings assesses quality evidence, publishes Glutton Profiles and applies new score sets. The [assessment rerun guide](assessment_reruns.md) describes policy reconciliation and operator recovery.

The paths described here are for the individual viewer. [Collective experiential film knowledge](glutton-product-identity.md#film-knowledge-and-personal-preference) is a distinct product purpose for personal observations. Existing rating scores, profile revisions and recommendations use the current personal workflow and accepted Registry inputs. Comparisons, contextual choices and explanations are additional evidence to explore. Existing ratings, quality scores and profiles keep their own meaning and lifecycle. Any use of such evidence, or change to shared inputs, assessment or reassessment, requires its own design. [Evidence types](product_brief.md#611-experiential-film-knowledge-and-personal-evidence)

## How the pieces fit together

Saving a rating schedules scoring immediately. A change in journal text also requests a Glutton Profile refresh. Each scoring invocation captures the current published revision at the start and uses it only where journal evidence leaves qualities unresolved.

```mermaid
flowchart TD
    A["Save a rating"] --> B["ScoreRatingQualitiesJob"]
    A -->|Journal text changes| C["Record pending Profile generation"]
    C -->|Scheduled dispatch| D["RefreshTasteProfileJob"]
    M["Manual or policy trigger"] --> D
    D --> E["RefreshTasteProfile captures journals and film context"]
    E -->|Sufficient evidence| I["ObtainTasteProfileInference<br/>Reuse or commit validated result"]
    E -->|Clearing| S["BuildTasteProfileSynthesis in memory"]
    I --> S
    S --> P["PublishTasteProfile checks live evidence and coverage"]
    P -->|Advance| H["Commit revision, viewer request and job together"]
    P -->|Equivalent| K["Preserve original revision and citations"]
    H --> V["ScoreRatingQualitiesForUserJob"]
    V -->|Each current rating while pending| R["ScoreRatingQualities"]
    B --> R
    F["Current Registry set and definitions"] --> R
    R --> J["AssessRatingQualities resolves journal first,<br/>then applicable Profile groups"]
    J --> G["Reuse or commit assessment"]
    G --> T["AcceptRatingQualityScores checks freshness<br/>and keeps or replaces the set atomically"]
```

Scoring can start while a refresh is pending. The Profile specialist proposes recurring preferences. Jev judges individual qualities. Ratings interprets these judgments and assigns points. [Triggers and recovery](assessment_reruns.md#ratings-workflows)

| Record | What it represents |
| --- | --- |
| `RatingFilm` | The viewer's relationship to one film. It groups their submitted rating versions. |
| `Rating` | One submitted rating value and the viewer's original comments for that version. |
| `TasteProfileInference` | A validated specialist result with the complete journal and source context snapshot, including unchanged entries. A compatible unpublished inference can supply the next incremental basis. |
| `TasteProfileRevision` | An immutable snapshot of the viewer's relationship with horror. It identifies the original journal submissions and links directly to inference when generated under 4D. |
| `RatingQualityJudgment` | A validated journal or Profile batch with original questions, definitions, probabilities and provenance. |
| `RatingQualityAssessment` | The interpretation for this rating and accepted film set, including decisions and exact contributing batches. |
| `RatingQualitySet` | One immutable application, generated or observed, including superseded results. |
| `RatingQuality` | One signed contribution with an explicit source in a score set. |

Read [Rating quality assessment](#rating-quality-assessment) for how a rating becomes scores, and [Glutton Profile refresh](#glutton-profile-refresh) for how later profile revisions affect them.

## Score sources

The `rating_qualities.score_source` column records which source supplied the judgment used to set the score, including zero-point scores. The overall rating can still help determine how an accepted journal or profile judgment translates into points. The assessment records the supporting evidence and its provenance.

| Score source | Evidence |
| --- | --- |
| `rating_journal` | The film's rating journal supports a judgment about the quality or its execution. |
| `glutton_profile` | The Glutton Profile supports a judgment about a quality the journal leaves unresolved. |
| `rating` | The overall film rating supplies the baseline. |

| Rating | Baseline | Profile reinforces | Direct reinforcement | Direct exception |
| --- | ---: | ---: | ---: | ---: |
| Brilliant | +2 | +3 | +5 | −5 |
| Pretty Good | +1 | +3 | +5 | −5 |
| Not For Me | −1 | −3 | −5 | +5 |
| Garbage | −2 | −3 | −5 | +5 |

A direct journal judgment about the underlying quality takes precedence. Ruling a quality out yields zero points. Strong profile evidence can reinforce the rating or yield zero points when it rules out the quality or supports an exception. The current journal policy accepts praise and criticism about execution independently. A journal that values what the quality offers can yield +3 regardless of the overall rating, even alongside execution criticism. Execution criticism alone yields zero points. The assessment retains the particular judgment behind each score.

The [cutover audit](operations/ratings_scoring_cutover.md) establishes historical sources from recorded journal decisions first, then actual Profile determinations. A zero or the presence of a Profile alone cannot establish the source. Earlier classifications and embedded processing records are retired.

## Rating quality assessment

### From submission to applied scores

Saving a revision commits its `ScoreRatingQualitiesJob` on `ratings` and any request for changed journals. The viewer can continue immediately. The single-rating job, viewer scoring after publication and authorised reconciliation use [ScoreRatingQualities](../app/services/ratings/quality_scoring/score_rating_qualities.rb). GoodJob limits duplicate jobs. A per-rating PostgreSQL advisory lock serialises scoring across entry points without holding a write transaction during model calls. Missing, inactive or superseded work cannot publish. No accepted film qualities means no scoring and no manufactured empty application.

Each judgment operation loads its own configuration only when called. Matching a persisted batch requires the complete applicable question scope. Its probabilities were validated on creation. Every scoring invocation reads today's Registry membership and definitions, including name, match rule and exclusions. Historical definitions describe their original work. The latest published Glutton Profile matters only for unresolved qualities. [Ownership, sequencing, reuse and recovery diagrams](ai_artefact_cutover_design.md#ratings-quality-scoring)

### Choosing journal, profile, or baseline scores

1. `AssessRatingQualities` asks `ObtainJournalJudgment` for a complete batch if the rating has notes (up to 8,000 characters). Match the rating, reaction, definitions, rendered questions, model and journal v2. The current Judge defines five questions per quality covering preference and execution. The check renders every question in its policy. The recorded IDs establish the original group scope. Limit the journal check to 560 qualities and either request to 192 KiB. Each check validates native Jev output and commits a successful batch before returning. Immutable relationships supply the original text.
2. Composition v1 uses `InterpretQualityEvidence`. One preference needs at least 0.80 support and every competitor below 0.60. A strongly supported but contested preference remains unresolved. Without strong preference evidence, check execution praise then criticism independently at 0.80. An identical journal basis and composition can supply these decisions directly. A complete direct result needs no Profile dependency.
3. For remaining qualities `ObtainProfileJudgments` resolves complete groups (currently three questions each) against the same viewer-film lineage, published revision, reaction, definition, model, rendered questions and Profile judgment policy v1. It takes the earliest compatible original batch for each group, even after a rating revision, and asks only missing groups. Absent or empty Profiles require no call. No accepted determination after an actual call retains its origins and undecided result.
4. A compatible assessment must match the rating, film set, definitions, composition, journal judgment and applicable Profile revision and question-to-batch map. Otherwise interpret the resolved groups and commit a new assessment. Judgment and assessment writes recheck for a concurrent winner under the rating-film lock.

### Applying a score set

`AcceptRatingQualityScores` locks the owner, rating film, rating and relevant Registry inputs. It checks active ownership, latest rating, current film set and definitions, applicable Profile and policy freshness. An unchanged current assessment and scoring v1 return the existing complete set. With the expected head still current, `Rating#accept_quality_set!` uses `RatingQualityScores` and commits the set, members and pointer together. For each quality, `RatingQualityAssessment#resolved_evidence_for` returns the winning source and determination. A journal decision wins, then an eligible Profile decision, otherwise the overall rating with no determination. `RatingQualityScores` calculates the signed score for that explicit combination. A scoring-only change can use the same assessment. The previous pointer survives any failed transaction. No pointer, an accepted set with no members and a completed but unaccepted assessment are distinct states.

## Glutton Profile refresh

The taste profile derives exclusively from explicit notes. Rating values, derived quality scores and profile-informed inferences must never feed back into it as user statements. Record pending profile work when a viewer submits or revises a rating with changed notes. The 15-minute GoodJob trigger dispatches individual jobs for these durable requests in production. Operators can queue the same dispatch from Rails console. Every invocation resolves current journal evidence. Film context changes alone do not request work, but an invoked refresh considers them even when text is unchanged. Equivalent replacement journals can preserve the revision when relevant film context and policies also match. The inference payload uses a list of per-film note changes with complete before and after text and the corresponding rating IDs. Initial inference presents each current note as an addition. Within the same inference policy an incremental refresh can include a compatible earlier inference’s narrative and claims, with their cited passages and exact matches in the current notes. An inference policy change uses current journals as fresh evidence without previous claims. An edit can preserve the same intent through different wording, and an exact match can change meaning in context. Only current notes can support new citations. If a removal leaves no citable current evidence in the request, include the remaining unchanged notes as context. Publish an empty profile without a model request when fewer than two films have journal notes. Rating quality assessments can still use journal evidence and the overall rating baseline.

The specialist receives the film title and stored Wikipedia paragraphs alongside the viewer’s original journal notes. Film context helps resolve references. The viewer's notes support the conclusions. The narrative addresses the viewer directly and describes recurring preferences supported by journals for at least two films. It can use a film detail to clarify a condition or exception. The specialist returns the full narrative, anchored conclusions and a concise Home preview. Jev uses the full narrative in the profile evidence check. The published revision stores each standalone conclusion, its position in the narrative, an explanation of how the evidence supports or qualifies it, and citations that identify the source rating version and exact character range. Inference verifies each unique quote and its eligibility before commit. Synthesis maps the journal IDs and computes character ranges in memory. The immutable inference stores evidence, the structured response, incremental basis, inference version and accounting. New revisions retain the processing version and reference inference directly when generated. The revision owns its accepted summary and original journal references. Observed revisions have no processing link and supply no incremental context. Processing-only changes can reuse compatible inference. Unpublished work never supplies Profile text to scoring. Registered viewers can open their private Glutton Profile page, and superusers can request a refresh for their own profile there. The superuser-only Admin profile inspection displays the saved claims, excerpts and their original rating version IDs.

`ObtainTasteProfileInference` keeps the full film context and uses a 4,000,000-byte application cap for serialized input, instructions, and schema. The 100 largest stored film contexts in the development catalogue total about 3.8 MB before notes and request overhead. This is a request size guard, and OpenAI separately enforces the model's input token limit.

### Rating quality scoring after profile publication

Publication derives the viewer from the revision’s Profile, upserts `RatingQualityScoringRequest`, queues `ScoreRatingQualitiesForUserJob` and supersedes the viewer’s pending revision atomically. The job checks the outstanding request, works through current ratings and acknowledges only the matching revision after completion. An interruption leaves the obligation outstanding. Recover through the [ordinary jobs](assessment_reruns.md#operator-recovery). A fully journal-resolved assessment remains valid regardless of publication. For a Brilliant rating, +5 from the journal, +3 from the Profile and +2 from the overall rating can become +5, +2 and +2 when the new Profile no longer supports the second quality.

### When the newer assessment finishes first

If revision 2 publishes during revision 1 work, the older Profile-dependent candidate cannot apply even if no scores exist yet. The pending revision 2 job supplies the current result. If the earlier candidate committed before publication, its set remains in history. The job never clears a newer request.

### Consistency check before profile work

Apply the [AI model services design](ai_model_services_design.md) before changing the Glutton Profile refresh or profile evidence check. Compare the proposed roles with the journal evidence check and Registry initial assignment. Record intentional differences in the working task. Rating quality reassessment must preserve compatible journal evidence and prevent stale or duplicate contributions.

## Assessment and synthesis persistence

The checks persist successful judgments with original model, policy, operation UUID, trace correlation, timing and native usage and estimated cost. The assessment retains decisions and links, without copying probabilities or provider exchanges. The set records the applicable scoring version and assessment for generated scores. Observed sets preserve business facts only. Profile inference commits before non-persistent synthesis. Only publication, the user scoring request and enqueue commit together. [Lifecycle and recovery](ai_artefact_cutover_design.md#glutton-profile-refresh)

Failures appear in GoodJob. Earlier committed work remains available on ordinary retry. Investigate possible billing before retrying a failed request. There is no automatic provider retry. `bin/dev` runs the local worker, while scheduled Profile dispatch is production-only. [Background processing](development.md#background-processing) · [Policy reconciliation](assessment_reruns.md#assessment-policy-changes) · [Metadata and privacy](ai_maintainer_reference.md)

## Published score boundary

Ratings exposes current applied scores. As with Film, the aggregate owns its set history and belongs to the current set. `rating.rating_qualities` reads only that set. Select a historical set explicitly for prior members. [Recommendations](recommendations_design.md#current-match-and-admission) owns the matching formula, eligibility and queue. Registry owns film-quality membership and its separate support policy. Reprocessing replaces derived contributions, and late work from superseded inputs cannot restore them.

## Historical ratings and quality scores

Preserve each submitted rating and its notes. A replacement takes effect on successful submission. Currentness uses the highest Rating ID. The owner direction of 27 October 2026 proposed an explicit previous-version boundary (`superseded_at`, optionally `superseded_by_id`). Those fields remain deferred, as do activation, draft review and a separate commitment step.
- For ratings created by submission, the version's start is its persisted submission time (currently creation time); the previous version ends at the same replacement boundary. A historical version applies when its start is at or before `t` and supersession is absent or after `t`. Do not infer currentness merely from the largest ID once explicit validity is implemented.
- Preserve generated rating-quality scores and their association with the rating version that produced them. Taste-profile changes use the replacement/history pattern to produce new derived results without overwriting historical scores or representing unchanged notes as fresh user evidence. A system-generated replacement is not a new user endorsement. Each replacement adds a set and members. An assessment may support multiple scoring versions.
- Submission time and score availability are different when processing is deferred. Recommendation computation must identify which completed score set actually applies; do not pretend newly calculated scores were available at the review's creation. Use the pointer on the current rating. The previous submission does not substitute for an unscored revision. This does not introduce user-facing activation for reviews.
- Recommendations owns any future decision to snapshot historical match evidence. Its [current match and explanation contract](recommendations_design.md#coverage-and-future-explanations) separates the live read from that deferred design.
- Qualities have explicit meanings/boundaries for JEV assessment. Preserve the meaning actually assessed in historical explanations through stable concept identities or the minimal required meaning revision/saved content. A mutable name/category reference alone must not silently reinterpret old scores. Observed scores lack historical definitions. Do not invent explanations for them.

A future podcast or personal review comparison could use earlier expectations and the later viewing reaction. Use actual historical evidence and signed contributions. Freeze the earlier expectation at its own evidence boundary if this activity is designed, so later notes or profile updates cannot change what the viewer would originally have seen. This is personal reflection, separate from Film Analysis and production reporting.

Currentness still uses the highest Rating ID. Submission and replacement save the rating and notes. Applying an assessment creates its quality scores. Existing ratings can receive scores once evaluated. Earlier superseded ratings retain their original submissions and notes. Explicit supersession timestamps remain planned.

### Score changes shown to viewers

A stored quality score is the film’s signed contribution to the viewer’s profile. The profile totals the latest applied scores for current ratings. A first rating contributes against zero. When an edit replaces a film’s contribution from +3 to +1, the profile total for that quality drops by 2.

Rating History compares a rating’s first applied score set with the film’s latest earlier score set available when that rating was saved. During the current rating flow, the sidebar compares the latest applied scores with the film’s score set from before the flow began. Observed sets retain the original assessment creation clock for comparison only. Generated sets use acceptance time. Flow links require `score_set_id`, a valid `since` and viewer ownership. Former assessment parameters select nothing. Both comparisons treat missing qualities as zero and omit unchanged scores. [History comparison](../app/services/ratings/quality_scoring/rating_quality_changes.rb) · [Current-flow comparison](../app/services/ratings/quality_scoring/flow_quality_activity.rb)

The Ratings page updates its sidebar through `GET /rating/feedback`. `ScoringJobs` reads rating and viewer scoring status from GoodJob. The sidebar combines that status with the score changes and any summary update. [Assessment status](../app/services/ratings/quality_scoring/scoring_jobs.rb) · [Rating feedback](../app/components/ratings/rating_feedback.rb)

## Source refresh and accepted quality changes

Owner direction, 28 October 2026: a Wikipedia/source refresh alone does not trigger new rating-quality scoring. A deliberate change to the accepted qualities associated with a film should trigger reassessment. Score application uses the quality IDs captured in its assessment. Reassessment delivery remains future work. Definition/meaning changes can also require affected reassessment of direct evidence; category-only grouping edits do not.

Ratings owns replacing its affected current derived contributions and retains prior historical score sets; Recommendations owns its saved contributions and subsequent recalculation. Preserve original rating values and notes, avoid duplicate contributions and stale result replacement, and distinguish pending from completed outputs. Exact affected-input selection, acceptance and domain-event contracts for Registry changes remain separate work.

Historical Ratings records preserve the scores and provenance that contributed. Keep any future historical Recommendation record intelligible without reconstructing a former film analysis or association set. Registry retains assessment evidence separately from accepted associations; source purge and manual-edit provenance remain separately scoped in [film-quality requirements](film_quality_requirements.md#historical-score-records).

## Notes capture boundary

Ratings saves original notes atomically with the rating version, even when the film has no accepted qualities. The journal judgment belongs to its source rating. Profile synthesis reads original notes from current rating versions across films.
