# Model assessment reruns

This guide covers 4D scoring, Glutton Profile refresh and Registry initial assignment. Use the matching deployed revision. [Ratings cutover](operations/ratings_scoring_cutover.md#production-outcome) · [Profile cutover](operations/profile_cutover.md#production-outcome)

## Ratings workflows

| AI service | What it reads | What it produces |
| --- | --- | --- |
| **Glutton Profile refresh** | Current journals and relevant film context | Validated inference when applicable, in-memory synthesis and a published revision when coverage advances. |
| **Rating quality scoring** | One saved rating, its film’s accepted qualities, its journal when present, and the latest published Glutton Profile when available | A compatible assessment and accepted set when there are qualities to score. |

A rating quality assessment has two evidence checks, each with its own Jev question policy:

1. The **journal evidence check** asks what the viewer wrote about this film’s qualities.
2. The **profile evidence check** uses the published Glutton Profile to judge the qualities the journal leaves unresolved.

A **background job** runs the work in GoodJob. A scheduled dispatcher can admit individual profile jobs. Each individual profile job handles one viewer. A **model invocation** is one native inference request. An evidence check can reuse saved answers and skip an invocation. A **question** is an individual typed judgment within a Jev request. Judgments, assessments and Profile inference have independent commits. Profile synthesis has no stored record.

The overall rating supplies the baseline for qualities neither check resolves. It needs no model request. Publishing a Glutton Profile revision can trigger rating quality scoring jobs, which use the published profile as an input. [Rating quality assessment](ratings_scoring_design.md#rating-quality-assessment) · [TypeSafe System One API](https://docs.typesafe.ai/api/system-one.md)

## Rating edits and Glutton Profile refreshes

```mermaid
flowchart TD
    Save["Submit or edit a rating"] --> Single["Queue ScoreRatingQualitiesJob<br/>One job per saved rating ID"]
    Save -->|Journal text changes| Pending["Record a pending profile refresh"]
    Pending --> Refresh["Process pending refreshes<br/>Every 15 minutes in production"]
    Manual["Superuser requests a refresh<br/>of their own profile"] --> Individual
    Policy["Authorised policy reconciliation"] --> Individual
    Refresh --> Individual["Enqueue one refresh job per viewer"]
    Individual --> Initial{"No journals and no publication?"}
    Initial -->|Yes| Stop["No initial work"]
    Initial -->|No| Evidence{"Sufficient journals under current policy?"}
    Evidence -->|Yes| Inference["ObtainTasteProfileInference<br/>Reuse or validate and commit"]
    Evidence -->|No| Empty["Prepare an empty profile"]
    Inference --> Process["BuildTasteProfileSynthesis in memory"]
    Empty --> Process
    Process --> Accept{"Advances current coverage?"}
    Accept -->|Yes| Publish["PublishTasteProfile commits revision,<br/>scoring request and enqueue together"]
    Accept -->|Equivalent| Keep["Keep the existing profile"]
    Publish --> Viewer["Queue ScoreRatingQualitiesForUserJob<br/>One job per viewer and profile revision"]
    Single --> Score["ScoreRatingQualities"]
    Viewer -->|Each current rating while pending| Score
    Score --> Assess["AssessRatingQualities resolves applicable judgments<br/>and reuses or commits interpretation"]
    Assess --> Apply["AcceptRatingQualityScores checks freshness<br/>and keeps or atomically replaces the set"]
    Accept -.->|Write failure| Retry
    Process -.->|Failure after inference| Retry["Retain committed work and any pending request"]
    Assess -.->|Failure after a judgment| Retry
    Apply -.->|Write failure| Retry
    Retry -.->|Eligible retry| Resolve["Re-enter the corresponding job with current inputs"]
```

Saving a rating commits its scoring job and any pending profile refresh together. Publishing a profile commits its pending scoring request and job with the revision. A newer profile revision supersedes the previous pending request.

After publication, the rating quality scoring can reuse saved journal judgments when their policy and inputs still match. It runs the profile evidence check for unresolved qualities using the newly published revision.

## Assessment policy changes

Ratings owns compatibility and runs historical reconciliation on operator authorisation. Run the applicable command from a production worker shell after confirming deployment is stable, both services run the intended effective policies, and the scope and potential model spend are authorised. Dev and test can invoke the same tasks against their own databases.

```sh
RAILS_ENV=production RATINGS_RECONCILIATION_APPROVED=1 RATINGS_SCOPE=journal bin/rails ratings:reconcile_quality_scoring_policies
RAILS_ENV=production RATINGS_RECONCILIATION_APPROVED=1 bin/rails ratings:reconcile_glutton_profile_policies
```

Run either command independently. Production requires the explicit approval flag and Rails checks for pending schema migrations. Both commands report `eligible` and `enqueued` counts, including zeroes. The profile command immediately queues individual jobs for active viewers with missing or stale applicable processing or pending journal evidence, including first profiles. It counts each viewer once. GoodJob coalesces waiting jobs of the same kind and serializes manual and system execution per viewer. With sufficient evidence, reuse compatible inference and project publication fields again. Equivalent coverage keeps the revision and citations without a scoring request. Relevant film-context changes count on invocation even with unchanged notes. They schedule nothing alone.

The first command illustrates journal scope. Choose exactly one approved population below. There is no default. Scoring uses [independent versions](ai_architecture_standardisation.md#forward-only-ai-policy-versions). Profile refresh keeps pending generations and processing markers. Scope selects eligible viewers. The individual job resolves dependencies under all active policies. Earlier jobs can commit before an enqueue failure. Review partial progress and the remaining budget before rerunning.

### Glutton Profile refresh

Optionally set `PROFILE_SCOPE=inference` or `PROFILE_SCOPE=processing` on the Profile command to select an approved policy family. The default `all` covers both. All modes include outstanding journal requests once per active viewer. Review this work in the budget. No policy command creates journal requests. Inference reconciliation includes superseded inference, even a generated no-pattern result that may now require clearing. Where the current revision has no inference, check current journal sufficiency under the active policy. Observations and deterministic clearing remain distinct regardless of later threshold changes. The job uses the same processing path for every trigger, including changes to relevant film context with unchanged journals. The individual worker rebuilds from current journals without carrying forward prior conclusions when the inference policy changed. A processing change lets the worker reuse compatible inference and recompute the citation ranges. It publishes an empty revision without a model request if the current evidence is now below the applicable minimum (two films in v2). Publication triggers rating quality scoring through the usual path.

### Rating quality assessment

Select current submissions of active viewers. The task rechecks eligibility under the rating-film lock and avoids unfinished single-rating jobs. It passes only the rating ID. Concurrent entry points serialise scoring per rating. `eligible` counts candidates including those already scheduled. An authorised repeat can enqueue completed candidates again.

| `RATINGS_SCOPE` | Candidate population |
| --- | --- |
| `journal` | Ratings with notes and current film-quality members |
| `profile` | Ratings with current film-quality members and a nonempty current published Profile |
| `composition` | Ratings with a current score set |
| `scoring` | Ratings with a current score set |

These queries do not inspect policy versions or predict journal precedence. Every job resolves current evidence through the ordinary producers. Compatible work writes no artefacts. A composition change can reuse both judgments and a scoring change can reuse the assessment. A deployment, content change or missing provenance never starts scoring. An authorised invocation on observed history may incur fresh inference. Allow for this when agreeing scope and cost.

### Artefact reconciliation

An observed Profile without processing provenance takes the same path as a superseded inference policy. On the first eligible refresh with sufficient evidence, budget for a fresh inference over **all current journals**, even if none changed or the authorised scope is processing only. No earlier conclusions enter that request. A later refresh can use incremental context from a compatible policy. A synthesis-only change reuses compatible inference including an unpublished result. Retry recomputes the projection. An invalid specialist result creates no inference. Missing lineage and catalogue updates alone never dispatch a refresh. The [4D runbook](operations/profile_cutover.md) covers old failed job recovery.

After a baseline exists, a Profile refresh admitted with fully compatible policy and relevant journal evidence keeps its published revision and original citations, even when a rating ID has changed. If a journal request was captured, acknowledge only that generation after successful publication or a valid no-op. GoodJob attempts can fail while the domain request stays pending and an independently persisted compatible inference remains reusable. Explicit policy-only work continues through GoodJob without creating a journal request. [Work management and recovery](ai_artefact_cutover_design.md#work-management-and-recovery)

Deploying a policy starts no historical processing. After successful deployment, an authorised operation can select every affected Profile, an affected rating subset or a selected set of future Film Analysis records. Existing accepted state is authoritative until valid replacement. A new effective policy receives a higher immutable version in its own sequence. There are no cross-version equivalence declarations. Deliberate reruns under an unchanged policy, such as after a provider quality incident, remain deferred until a concrete need exists.

[Policy and compatibility contracts](ai_artefact_cutover_design.md#compatibility-and-production-ownership)

## Initial film quality assignment

Registry uses Jev judgments and applies its own selection rules. This workflow sits outside Ratings scoring and Profile refresh.

```mermaid
flowchart TD
    Import["Public discovery import<br/>with usable TMDB and Wikipedia context"] --> Queue["Queue AssignInitialFilmQualitiesJob<br/>on registry_assignment"]
    Queue --> Check{"Usable sources and no current set?"}
    Manual["Seed load or operator request"] --> Check
    Check -->|No| Ineligible["Assignment is ineligible"]
    Check -->|Yes| Judge["ObtainFilmQualityJudgment<br/>Reuse or validate and commit"]
    Judge --> Assess["AssessInitialFilmQualities<br/>Reuse or commit selection"]
    Assess -->|Supported qualities| Apply["AcceptInitialFilmQualities<br/>Check freshness and commit set and pointer"]
    Assess -->|Zero matches| Review["Retain completed assessment without a set"]
    Assess -->|Selection failed| Keep["Retain judgment only"]
    Apply -->|Write failed| Both["Retain judgment and assessment"]
    Keep -.->|Authorised retry| Check
    Both -.->|Authorised retry| Check
```

Seed loads and operators can call initial assignment directly. A selection failure leaves the committed judgment reusable. An acceptance failure retains both stages. A changed cap requires a fresh selection only. Zero matches retain the warning on eligible replay. Missing artefacts never initiate work. See the [initial assignment guide](development.md#assign-initial-film-qualities) for application failures, warnings and retained evidence.

## Operator recovery

Run these in the intended environment with [AI configuration](ai_configuration.md) in place. The entry points still apply the usual eligibility checks and can lead to live provider calls.

| What to recover | Entry point | What to check |
| --- | --- | --- |
| A failed scoring job | `Ratings::ScoreRatingQualitiesJob.enqueue!(rating_id)` | Check the failure and request budget before enqueueing. Deleted or superseded ratings cannot apply. Current ratings resolve relevant judgments and interpretation before deciding whether the accepted set already covers them. A failed provider call leaves the last applied scores intact. |
| Pending Glutton Profile evidence | `Ratings::DispatchPendingProfileRefreshesJob.perform_later` or the next scheduled dispatch | Check the individual GoodJob executions, evidence requests and accepted revisions. Failed runs retain the request for another pass. |
| Failed policy-only profile refresh | Retry the individual job in GoodJob after reviewing the failure and budget, or rerun the authorised profile reconciliation command | The last accepted revision remains current. The worker checks compatibility again before synthesis. |
| Individual Glutton Profile refresh | An active superuser uses the refresh control on their own profile or calls `Ratings::TasteProfiling::RefreshOwnTasteProfile.enqueue!(user_id:)` with their ID | The operation checks authorisation before enqueue and again in the worker. When relevant evidence including film context and policy still match, projection preserves the published revision. |
| Failed rating quality scoring jobs after profile publication | `Ratings::ScoreRatingQualitiesForUserJob.enqueue!(user_id: user_id, profile_revision_id: revision_id)` | Use the current pending revision. The job visits current ratings while that target remains pending. Scoring resolves compatible work even for ratings with an accepted set. Completion acknowledges only the matching target. |
| Failed initial attribution or zero matches | Review the individual job first. For eligible work use `Registry::QualityManagement::AssignInitialFilmQualities.call(film_id: film_id)` or `Registry::AssignInitialFilmQualitiesJob.perform_later(film_id: film_id)`. | Require usable source context and no current set. Check existing deliveries before admitting work. Technical errors remain on the execution. Zero matches keep the completed assessment. See [initial assignment](development.md#assign-initial-film-qualities). |
| A failed policy reconciliation command | Rerun the relevant authorised [Ratings task](#assessment-policy-changes). | Earlier records may have committed. Admission preserves existing jobs and journal requests. For an assessment that has already failed, inspect the failure and choose one recovery route. |

## Reruns Glutton does not support

- **Force regeneration.** Candidate selection cannot override compatible scoring artefacts. Recover failed or missing work through ordinary jobs. Bump the owning version for an effective policy change.
- **Replace a film’s accepted qualities.** Initial assignment refuses a film with any current accepted set. TMDB refresh preserves them. Admin additions and removals and model-suggested changes are deferred. Changes to accepted qualities or their definitions have no automatic trigger for reassessing existing ratings. [Registry delivery plan](implementation_plan.md#delivery-order) · [Ratings scoring design](ratings_scoring_design.md#source-refresh-and-accepted-quality-changes)

## Evidence and prompt checks

Use `RatingQualityAssessment`, `TasteProfileInference`, `TasteProfileRevision` and `FilmQualityAssessment` to see what was assessed. Follow a film assessment to its judgment and a rating assessment to its journal judgment and Profile origins. Observed sets lack inference evidence. GoodJob shows job delivery and failures. Follow the business operation UUID to the operation and its native inference spans in Honeycomb. Earlier records can have historical Foundation attempt details. [AI model services design](ai_model_services_design.md)

The [synthetic rating-quality benchmark](development.md#rating-quality-prompt-benchmark) exercises candidate questions using synthetic notes. It checks expected scores and evidence sources without updating saved rating scores. The [synthetic profile synthesis harness](development.md#profile-synthesis-live-verification) verifies the native OpenAI path with explicit approval. Recommendation ranking uses saved quality scores and runs without a model call. [AI configuration](ai_configuration.md) · [Recommendation scoring](recommendations_design.md#current-match-and-admission)
