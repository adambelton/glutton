# Model assessment reruns

This guide describes deployed Ratings reconciliation, ordinary recovery and Registry initial-assignment retries. The planned Slice 4C and 4D changes are identified separately below. The [AI maintainer reference](ai_maintainer_reference.md) describes the execution paths, and the [AI plan](ai_architecture_standardisation.md#forward-only-ai-policy-versions) governs future policy identifiers.

## The two Ratings assessments

| AI service | What it reads | What it produces |
| --- | --- | --- |
| **Taste profile synthesis** | The viewer’s rating journals across films | A new Glutton Profile revision, including the full narrative and Home preview. OpenAI synthesizes recurring preferences. |
| **Rating quality scoring** | One saved rating, its film’s accepted qualities, its journal when present, and the latest published Glutton Profile when available | One assessment and one set of quality scores for that rating. |

A rating quality assessment has two evidence checks, each with its own Jev question policy:

1. The **journal evidence check** asks what the viewer wrote about this film’s qualities.
2. The **profile evidence check** uses the published Glutton Profile to judge the qualities the journal leaves unresolved.

A **background job** runs the work in GoodJob. A scheduled dispatcher can admit individual profile jobs. Each individual profile job handles one viewer. A **model invocation** is one native inference request. An evidence check can reuse saved answers and skip an invocation. A **question** is an individual typed judgment within a Jev request. Domain assessment and synthesis models retain proposals and evidence under their own lifecycles.

The overall rating supplies the baseline for qualities neither check resolves. It needs no model request. Publishing a Glutton Profile revision can trigger rating quality reassessments, which use the published profile as an input. [Rating quality assessment](ratings_scoring_design.md#rating-quality-assessment) · [TypeSafe System One API](https://docs.typesafe.ai/api/system-one.md)

## Rating edits and Glutton Profile refreshes

```mermaid
flowchart TD
    Save["Submit or edit a rating"] --> Single["Queue AssessRatingQualitiesJob<br/>One job per saved rating ID"]
    Save -->|Journal text changes| Pending["Record a pending profile refresh"]
    Pending --> Refresh["Process pending refreshes<br/>Every 15 minutes in production"]
    Manual["Superuser requests a refresh<br/>of their own profile"] --> Individual
    Policy["Authorised policy reconciliation"] --> Individual
    Refresh --> Individual["Enqueue one refresh job per viewer"]
    Individual --> Compare{"Did journal text or the synthesis policy change?"}
    Compare -->|No| Keep["Keep the existing profile"]
    Compare -->|Yes| Evidence{"Notes cover at least two films?"}
    Evidence -->|Yes| OpenAI["Synthesize the profile with OpenAI"]
    Evidence -->|No| Empty["Prepare an empty profile"]
    OpenAI --> Publish["Publish the new profile revision"]
    Empty --> Publish
    Publish --> Viewer["Queue ReassessRatingQualitiesJob<br/>One job per viewer and profile revision"]
    Single --> Score["Run a rating quality assessment"]
    Viewer -->|Each current rating| Score
```

Saving a rating commits its assessment job and any pending profile refresh together. Publishing a profile commits its pending reassessment and job with the revision. A newer profile revision supersedes the previous pending request.

After publication, the rating quality reassessment can reuse saved journal judgments when their policy and inputs still match. It runs the profile evidence check for unresolved qualities using the newly published revision.

## Assessment policy changes

Ratings owns compatibility and runs historical reconciliation on operator authorisation. Run the applicable command from a production worker shell after confirming deployment is stable, both services run the intended effective policies, and the scope and potential model spend are authorised. Dev and test can invoke the same tasks against their own databases.

```sh
RAILS_ENV=production RATINGS_RECONCILIATION_APPROVED=1 bin/rails ratings:reconcile_quality_assessment_policies
RAILS_ENV=production RATINGS_RECONCILIATION_APPROVED=1 bin/rails ratings:reconcile_glutton_profile_policies
```

Run either command independently. Production requires the explicit approval flag and Rails checks for pending schema migrations. Both commands report `eligible` and `enqueued` counts, including zeroes. The profile command immediately queues individual jobs for active viewers with stale accepted syntheses or pending journal evidence, including first profiles. It counts each viewer once. GoodJob coalesces waiting jobs of the same kind and serializes manual and system execution per viewer. A repeated job skips synthesis when the current revision already covers its evidence and policy.

Ratings checks active viewers’ saved results. It currently compares effective policy contents. Slices 4C and 4D establish version-based compatibility for new artefacts. Every effective policy change gets a new immutable version. [Forward-only policy versions](ai_architecture_standardisation.md#forward-only-ai-policy-versions) Each rating admission locks its rating film, rechecks the current rating and applied policy, and inserts the GoodJob row within the transaction if no unfinished assessment job exists for that rating. Profile reconciliation reads accepted revisions and existing evidence requests. Policy-only work lives in GoodJob. Admission preserves evidence request generations and processing markers. If enqueueing fails, earlier jobs may already be committed. Review the error and rerun the relevant command to admit remaining work.

### Glutton Profile assessment

A changed synthesis prompt or response schema makes a saved profile whose last synthesis combined notes from at least two films eligible for policy reconciliation. This also covers profiles whose synthesis found no recurring preference. The individual worker rebuilds from current journals without carrying forward prior conclusions when the policy changed. It publishes an empty revision without a model request if the current evidence is now below the two-film minimum. Publication triggers rating quality reassessment through the usual path.

### Rating quality assessment

Rating quality reconciliation considers current ratings with an applied score set. A journal policy change applies to ratings with notes. A profile evidence policy change applies to ratings whose assessment used the profile evidence questions. Missing or failed initial assessments can be recovered through their individual rating job.

| Policy change | What the rating quality reassessment does |
| --- | --- |
| **Journal evidence policy only** | Run the journal evidence check with the new questions. For qualities it leaves unresolved, reuse answers from the previous profile evidence check when the profile revision, policy, model and quality definitions match. Ask the profile evidence questions for the remaining qualities. |
| **Profile evidence policy only** | Select ratings that used the old profile evidence questions. Reuse journal judgments when their policy and inputs match, then run the new profile evidence questions for the unresolved qualities. |
| **Both evidence policies** | Run the journal evidence check with the new questions, then run the profile evidence check with the new questions for whatever remains unresolved. |

Each check uses one effective policy. Its answers can come from different requests when the inputs still match. The new rating quality assessment records its own requests and links any reused answers to their original assessments. The business operation UUID correlates new native inference spans with the owning operation in Honeycomb. Moving the existing policies to native judges does not make saved scores eligible for reconciliation.

GoodJob tracks individual rating jobs. When separate job paths reach the same rating, a PostgreSQL session lock serializes scoring and the next job checks the accepted result before deciding whether it needs a model call. The scheduled dispatcher queues pending evidence requests. Each viewer's refresh job acknowledges only the generation it captured after a successful refresh or compatibility check. Applied scores link to their `RatingQualityAssessment`. A queued job or pending request does not indicate accepted replacement results. [Ratings enqueuer](../app/services/ratings/quality_scoring/enqueue_rating_quality_reassessments.rb) · [Profile reconciliation service](../app/services/ratings/taste_profiling/reconcile_profile_policies.rb)

### Planned artefact reconciliation

Slices 4C and 4D retain the two authorised task and job entry points and their active-account, pending-request and duplicate-job checks. Scope selection uses the requested population, accepted policy coverage and applicability. A worker then applies capability admission and individually resolves the required artefacts. Reconciliation queries may read version and applicability fields on accepted records and their dependencies. The producers own evidence equivalence, question coverage and reusable artefact lookup.

| Authorised change | Candidate scope and admitted work |
| --- | --- |
| Ratings journal or Profile evidence inference | Select current applicable ratings using accepted evidence coverage and safe eligibility filters. Resolve applicable judgments through assessment. A journal change can open or close Profile coverage. |
| Ratings composition | Select current ratings in scope using the accepted assessment’s composition version and applicability. Reuse compatible judgments and obtain missing eligible coverage before composing a replacement assessment. |
| Ratings scoring | Select current ratings in scope whose accepted scoring version needs replacement. Resolve the existing compatible assessment when dependencies still match, then calculate and accept new scores. The normal scoring job must admit this even when the two evidence policies match. |
| Glutton Profile inference | Select applicable active Profiles by accepted inference coverage, preserving pending evidence and valid no-pattern cases. Rebuild from current journals when the active inference policy changes and evidence remains sufficient. |
| Glutton Profile processing | Select applicable active Profiles by accepted processing coverage even when journals and the inference policy match. Reuse the compatible inference behind the published revision when available. Publish a validated replacement and initiate reassessment through ordinary publication. |

A Profile refresh admitted with fully compatible policy and relevant journal evidence keeps its published revision and original citations, even when a rating ID has changed. If a journal request was captured, acknowledge only that generation after successful publication or a valid no-op. GoodJob attempts can fail while the domain request stays pending and an independently persisted compatible inference remains reusable. Explicit policy-only work continues through GoodJob without creating a journal request. [Work management and recovery](ai_artefact_cutover_design.md#work-management-and-recovery)

Deploying a policy starts no historical processing. After successful deployment, an authorised operation can select every affected Profile, an affected rating subset or a selected set of future Film Analysis records. Existing accepted state is authoritative until valid replacement. A new effective policy receives a higher immutable version in its own sequence. There are no cross-version equivalence declarations. Deliberate reruns under an unchanged policy, such as after a provider quality incident, remain deferred until a concrete need exists.

Preserve legacy admission against the frozen cutover baseline. Missing independent records or unknown historical versions alone do not create reconciliation candidates. When a later operation is otherwise eligible, create and immediately reuse new validated artefacts under their own contracts. Registry retires legacy processing after verification. Ratings and Profile must determine which business evidence to retain before their cutovers. Verify these paths through the authorised task and normal jobs, including scoring-only and processing-only work and their dispatch counts. [Policy and compatibility contracts](ai_artefact_cutover_design.md#compatibility-and-production-ownership)

## Initial film quality assignment

Registry uses Jev to decide which qualities a film has based on its source material. This workflow sits outside the two Ratings reassessments.

```mermaid
flowchart TD
    Import["Public discovery import<br/>with usable TMDB and Wikipedia context"] --> Queue["Queue AssignInitialFilmQualitiesJob<br/>on registry_assignment"]
    Queue --> Check{"Usable sources and no current set?"}
    Manual["Seed load or operator request"] --> Check
    Check -->|No| Ineligible["Assignment is ineligible"]
    Check -->|Yes| Judge["Resolve a compatible judgment or call Jev"]
    Judge --> Assess["Resolve or produce the selection"]
    Assess -->|Supported qualities| Apply["Check freshness and accept the whole set"]
    Assess -->|Zero supported qualities or assessment failure| Review["Keep assessment for review<br/>An operator can try again"]
```

Seed loads and operators can call initial assignment directly. A selection failure leaves the committed judgment reusable. An acceptance failure retains both stages. A changed cap requires a fresh selection only. Zero matches retain the warning on eligible replay. Missing artefacts never initiate work. See the [initial assignment guide](development.md#assign-initial-film-qualities) for application failures, warnings and retained evidence.

## Operator recovery

Run these in the intended environment with [AI configuration](ai_configuration.md) in place. The entry points still apply the usual eligibility checks and can lead to live provider calls.

| What to recover | Entry point | What to check |
| --- | --- | --- |
| A failed rating quality assessment | `Ratings::AssessRatingQualitiesJob.enqueue!(rating_id)` | Check the failure and request budget before enqueueing. The worker skips deleted and superseded rating IDs, and skips work when applied scores already cover the current profile revision and applicable evidence policies. A failed provider call leaves the last applied scores intact. |
| Pending Glutton Profile evidence | `Ratings::DispatchPendingProfileRefreshesJob.perform_later` or the next scheduled dispatch | Check the individual GoodJob executions, evidence requests and accepted revisions. Failed runs retain the request for another pass. |
| Failed policy-only profile refresh | Retry the individual job in GoodJob after reviewing the failure and budget, or rerun the authorised profile reconciliation command | The last accepted revision remains current. The worker checks compatibility again before synthesis. |
| Individual Glutton Profile refresh | An active superuser uses the refresh control on their own profile or calls `Ratings::TasteProfiling::RefreshOwnTasteProfile.enqueue!(user_id:)` with their ID | The operation checks authorisation before enqueue and again in the worker. When journals and policy still match, the existing revision is reused. |
| Failed rating quality reassessments after profile publication | `Ratings::ReassessRatingQualitiesJob.enqueue!(user_id: user_id, profile_revision_id: revision_id)` | Use the current pending revision. Ratings skips individual ratings already assessed for that revision. |
| Failed initial attribution or zero matches | Review the individual job first. For eligible work use `Registry::QualityManagement::AssignInitialFilmQualities.call(film_id: film_id)` or `Registry::AssignInitialFilmQualitiesJob.perform_later(film_id: film_id)`. | Require usable source context and no current set. Check existing deliveries before admitting work. Technical errors remain on the execution. Zero matches keep the completed assessment. See [initial assignment](development.md#assign-initial-film-qualities). |
| A failed policy reconciliation command | Rerun the relevant authorised [Ratings task](#assessment-policy-changes). | Earlier records may have committed. Admission preserves existing jobs and journal requests. For an assessment that has already failed, inspect the failure and choose one recovery route. |

## Reruns Glutton does not support

- **Force reruns based on model settings, scoring code or source context alone.** Current checks compare saved prompt, schema and question policy contents. The planned slices establish authoritative inference and deterministic policy versions for new results. [Planned policy reconciliation](#planned-artefact-reconciliation) Failed or missing assessments can still be recovered through the normal operator entry points.
- **Replace a film’s accepted qualities.** Initial assignment refuses a film with any current accepted set. TMDB refresh preserves them. Admin additions and removals and model-suggested changes are deferred. Changes to accepted qualities or their definitions have no automatic trigger for reassessing existing ratings. [Registry delivery plan](implementation_plan.md#delivery-order) · [Ratings scoring design](ratings_scoring_design.md#source-refresh-and-accepted-quality-changes)

## Evidence and prompt checks

Use `RatingQualityAssessment`, `TasteProfileSynthesis` and `FilmQualityAssessment` to see what was assessed. Follow a film assessment to its judgment. Observed sets lack inference evidence. GoodJob shows job delivery and failures. Follow the business operation UUID to the operation and its native inference spans in Honeycomb. Earlier records can have historical Foundation attempt details. [AI model services design](ai_model_services_design.md)

The [synthetic rating-quality benchmark](development.md#rating-quality-prompt-benchmark) exercises candidate questions using synthetic notes. It checks expected scores and evidence sources without updating saved rating scores. The [synthetic profile synthesis harness](development.md#profile-synthesis-live-verification) verifies the native OpenAI path with explicit approval. Recommendation ranking uses saved quality scores and runs without a model call. [AI configuration](ai_configuration.md) · [Recommendation scoring](recommendations_design.md#current-match-and-admission)
