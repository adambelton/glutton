# Film Analysis domain and workflow

Status **Agreed direction. Domain implementation and validation pending.**  
Owner **Film Analysis**, a planned independent product domain.

This active implementation plan governs future Film Analysis. Move enduring decisions into maintained domain and architectural documentation when delivery is complete, then retire this plan. Start implementation after the preceding increments in the [AI standardisation plan](ai_architecture_standardisation.md#implementation-sequence-and-verification-gates). The [maintainer reference](ai_maintainer_reference.md) describes the running application. The [reference index](ai_and_film_analysis_references.md) identifies the private archive's authoritative editorial material, historical experiments and regression cases.

## Purpose and ownership

Film Analysis acquires, validates, interprets and maintains evidence-backed knowledge about films, particularly narrative construction and horror experience. Its knowledge supports reader-facing analysis, richer context for a later Registry JEV attribution study, and future comparison and enrichment. Give readers enough evidence to reconstruct how the film works. Give JEV scoped evidence, qualifications and conflicting readings without shaping the analysis around expected quality labels.

Registry remains authoritative for canonical film identity, metadata, source links it already operates, vocabulary and quality attribution. Film Analysis owns its own evidence, analysis, editorial decisions and knowledge lifecycle, using the canonical Registry film ID. Ratings owns private journals, preferences and scoring. Shared reads respect the existing access boundary. Any collective use of personal evidence requires a separate agreement about processing, privacy and ownership. [Domain boundaries](architecture_brief.md)

**Current implementation.** Registry has canonical films, source context and initial JEV quality attribution. The historical preview, film-brief migration and authoring workflow are outside the deployable baseline. The existing private archive and development publications remain recovery and regression references. Production seeding will use newly accepted knowledge from the validated workflow. The 257 historical development briefs remain archived.

## Canonical knowledge and briefs

A stable knowledge resource identifies each analysed film. Record the cut and evidence scope explicitly so observations and analyses can be compared without treating differently edited versions as interchangeable. Evidence and analytical records have independently identifiable versions. Acceptance and review decisions identify the actor, exact artifact version, decision, supporting reason and applicable policy. An immutable **knowledge revision** identifies a coherent accepted set of contributions and their relevant evidence and qualification versions. It can reference the set through a membership manifest and current pointer without duplicating every accepted record in a single document. Preserve historical reconstruction when records, evidence or approvals change.

| Record or concept | Meaning and boundary |
| --- | --- |
| Specialist submission | Immutable scoped output with its role, versioned instructions, expected contract, exact input manifest, acquisition provenance where available, and source and cut scope. It is eligible for review and possible acceptance. |
| Raw source observation | What a source reports or a matching-cut observation shows, with original origin, version, locator, language/edition, capture context and reuse restrictions. Keep conflicting observations even when curation resolves them. |
| Curated factual claim | A scoped, usable factual statement reconciled from identified observations. Record source limits, disagreement, reconciliation and raw observation dispositions. |
| Evidence qualification | A versioned clarification of strength, attribution, scope, edition or uncertainty. Distinguish inapplicable, sought and unconfirmed, ambiguous, conflicting and outstanding obligations. Shared limitations can be described once while each affected obligation remains traceable. |
| Chronological information | Stable scene and consequential beat identities, viewing order, confidence and cut. Amendments cite affected identities and preserve lineage. |
| Analytical contribution | A distinct interpretation or explanation with scope, significance and references to the exact evidence and qualifications. It can be accepted, held, superseded or excluded from a publication for a recorded reason. |
| Review finding and editorial decision | Independent review records a concrete issue or approval against exact versions. Editorial decisions select, consolidate, hold or exclude contributions with reasons. Correct the earliest stage that owns the problem and retain the decision trail. |
| Accepted knowledge | The authoritative coherent knowledge revision for the film. Promote through a freshness-checked Film Analysis action. A stale or withdrawn approval remains historical evidence. |
| Published representation | A spoiler-inclusive editorial artefact derived from one exact knowledge revision. Its editorial selection and publication status have a separate history from the underlying knowledge. |

The architecture preference is for **Film Analysis to own brief composition, validation, persistence, revision history and publication**. Registry consumes the published brief through an explicit authorization-aware cross-domain read. Every published brief revision identifies the exact knowledge revision used to produce it. Updating accepted knowledge does not implicitly republish a brief, and a presentation correction can create a brief revision against the same knowledge revision. Registry presentation alone does not give Registry ownership of the analytical lifecycle. Revisit ownership only if a future Registry-specific editorial representation develops an independent business lifecycle.

Use persistent database records from the first hybrid implementation, following the [agreed artefact conventions](ai_artefact_implementation_plan.md#d5--film-analysis-extends-the-same-conventions). A deterministic step, human contributor or AI specialist can produce a validated input under the domain contract. Approvals and downstream dependencies refer to exact versions. Codex-assisted work and future automated runs must submit, validate, review and accept through the same contracts and domain actions. Local files can carry bounded handoffs and rendered outputs. They do not establish current workflow state, authority or eligibility. The exact relational and structured-document design, revision membership representation and boundary for retained source bytes are decisions for implementation.

The [independent knowledge commitment](product_brief.md#independent-film-knowledge) concerns human-stewarded factual and narrative reference. Keep attribution, source and edition boundaries and rights with accepted evidence. The narrower commitment to appropriate reuse does not expose private observations, collective experiential intelligence or third-party assets outside their permissions. Registry can consume the published representation or separately consider its evidence for quality attribution under a defined, authorised read. Acceptance in Film Analysis does not mutate Registry’s canonical identity or accepted qualities. The interface, publication and persistence design remain decisions within their owning work. Structured public contribution and distribution are deferred.

## Editorial and evidence standard

### Establish the film and research baseline

- Build an independent chronology for the named released cut before analytical work. Use viewing order. Distinguish depicted action, reported events, inference, unresolved identity or order, and material that belongs to a different cut, an imagined event or nested fiction. A public-source chronology remains partial unless a separate check establishes continuous matching-cut coverage.
- Record explicit obligations for consequential changes in action, knowledge, relationships, stakes, options and outcomes. Name the actors, what they do, the immediate result, who learns what and the material aftermath. Preserve quieter enabling steps and unresolved contradictions. A turning point, a summary line or an exact but unrelated excerpt cannot substitute for a supported causal chain.
- Discover sources broadly across narrative, character, encounter, construction and wider thematic/formal scopes. Before evidence curation, verify research source readiness. Require a pool with at least **20 distinct, credibly independent source origins** with concrete eligible uses, coverage across applicable research topics, and a research record that identifies material narrative gaps. Check actual origination and edition scope. Syndication, repeated citations or substantially derivative accounts do not create new independent origins.
- Separate raw observations from the factual claims used by specialists. Link each observation to a disposition and each claim to supporting or conflicting evidence and qualifications. Preserve competing readings and multiple meaningful analytical uses of the same observation. Before specialist analysis, verify curated evidence readiness. Support consequential actions and causal relationships, address applicable evidence obligations, and resolve or explicitly qualify material gaps. The published brief must contain **at least 20 substantively cited independent source origins**. A counted reference must make a real contribution to a specific passage.

### Analyse and publish evidence readers can use

- Write concrete technical prose. Describe what the image, framing, performance, edit, sound or silence presents, and whose options or understanding change, before explaining an effect. Attribute production intent, reported facts and critic interpretations. A character's response is evidence of the portrayal, not proof of a viewer's response.
- Organise the reader-facing brief with Story Analysis first, including plot in viewing order, significant moments, characters and relationships. Provide identifiable roles and routes to consequential decisions and relationships. Use arc/context notes when later action changes what an earlier action means.
- Follow with Horror Analysis, covering Horror Experience, Horror Encounters and Horror Construction. In an encounter preserve its lead-in, the danger and constrained options, the technique or mechanism, the supported form and treatment, and the material aftermath. Construction covers attention and pacing, imagery and framing, and sound, music or dialogue. Explain mixed and changing effects and preserve relationships across sections through precise links.
- Record exact, semantically appropriate passage mappings from material published claims to their observation, contribution, qualification and source. Verify the actual assertion the passage makes. Shared citations, coincidental text and fallback fields do not establish semantic support. Use independent source-first checks, exact plan approval and final draft/render review. Record holdings and corrections against exact versions.
- Judge length and analytical coverage by evidence and reader use. Preserve each meaningful decision, cue or consequence when consolidating. Provide accessible routes to relevant scenes, people, qualifiers and sources. Page counts and checklist totals can indicate where to inspect, but set no arbitrary length or analytical coverage limits.

### Horror dimensions and governing taxonomy

| Dimension | Question it answers |
| --- | --- |
| Threat | What supported danger, vulnerability or coercion constrains the characters' options? |
| Mechanism | How do the scene's actions, staging, timing, disclosure or sensory techniques produce the effect? Describe the concrete means. Historical mechanism inventories are references. |
| Form | What kind of horror or discomfort does a specific cue and its effect support under the controlled taxonomy? |
| Treatment | How does the film frame or modulate that experience, including changes through comedy, action, spectacle or catharsis? |

Use the exact authoritative v2 definitions, inclusion and exclusion criteria in the [archive taxonomy reference](ai_and_film_analysis_references.md#private-film-analysis-archive). These 27 stable IDs are the complete screening vocabulary:

- `anticipation`, `suspense`, `dread`, `terror`, `startle`, `shock`
- `revulsion`, `bodily_violation`, `visceral_distress`, `claustrophobia`, `sensory_distress`
- `unease`, `uncanniness`, `paranoia`, `perceptual_uncertainty`, `disorientation`, `helplessness`, `contamination_anxiety`
- `social_discomfort`, `alienation`, `betrayal`
- `moral_distress`, `complicity`, `transgressive_discomfort`
- `grief`, `despair`, `existential_anxiety`

Screen every form independently against the whole film. A **defining** form contributes independently through recurrence, development, contrast, a sustained ordeal or a decisive or transformative experience. A single decisive or transformative experience can qualify when omitting it would materially weaken understanding of the film’s overall experiential identity. A **notable** form has meaningful but more limited relevance. **Incidental** evidence adds little to the film-wide account. A dominant form is defining with particularly strong organising force. Record insufficient and inapplicable evidence separately. Distinguish neighboring forms with separate cues, appraisals or stakes. Judge individual effects by what they contribute to the film-wide account. Include film-level forms when omission would materially weaken the analysis, with no arbitrary limit on their number. These forms are distinct from the Registry quality vocabulary and future rules for scorable qualities.

## Eleven isolated specialist responsibilities

Create one specialist class per responsibility. Each has narrow decision authority, versioned instructions and structured input and output. Give every task its own analytical context and scoped evidence packet, even when the same model can perform several roles. Concurrency can change scheduling, but does not combine role contexts or authorization. Use configured native `RubyLLM::Agent` and `RubyLLM::Judge` specialists for production-backed invocation. Film Analysis owns evidence, schemas and publication decisions. Use the overall business operation UUID across related specialist contexts. A specialist operation can use zero or several invocations. Persist useful validated submissions under Film Analysis ownership, with system authorisation, retention and source rights agreed for research, evidence and editorial content. This content belongs to the system and never to a placeholder user account. [Foundation AI](ai_maintainer_reference.md#foundation-ai)

| Specialist | Authoritative inputs | Output and decision boundary |
| --- | --- | --- |
| 1. Chronology | Film and cut identity, independent narrative checks | Scene and beat order, confidence, knowledge transitions and amendments. Leaves horror classification and selection to downstream roles. |
| 2. Research | Accepted chronology, obligations and independently consulted sources | Source ledger, raw observations, topic coverage, gap disclosures and amendment requests. Records evidence before curation. |
| 3. Evidence curation | Current chronology and source-ready research | Reconciled factual claims, raw observation dispositions, source boundaries and scoped qualifications. Adds no unsupported facts and chooses no publication content. |
| 4. Story analysis | Chronology and curated evidence | Actions, enabling steps, causal obligations, knowledge shifts, outcomes and aftermath. Leaves presentation selection to Editorial Planning. |
| 5. Character analysis | Chronology and curated evidence | Character decisions, behavior, relationships and arcs with observable cues and attributed interpretations. Keeps inferred motives qualified. |
| 6. Horror encounters | Chronology and curated evidence | Encounter bounds, threat, agency, mechanisms, supported local forms and consequences. Leaves whole-film judgements to Experience. |
| 7. Horror construction | Chronology and curated evidence | Pacing, attention, framing, imagery, effects and auditory patterns with source and cut limits. Keeps production or album evidence distinct from released placement. |
| 8. Whole-film horror experience | Curation and all four independent analytical submissions | Full 27-form screen, defining/notable/incidental distinctions, omission rationale and treatment synthesis. Does not score preference. |
| 9. Editorial planning | Current chronology, curation, analyses, Experience and eligible sources | Structured outline and disposition of contributions, consolidated selections and explicit gap disclosures. Does not compose or introduce unresearched facts. |
| 10. Composition | Independently approved exact plan and eligible evidence | Reader-facing brief draft with exact passage mappings. Returns unsupported gaps to the owning role and preserves the approved allocation of material. |
| 11. Independent review | Source-first checks followed by exact current evidence, plan, draft and render receipt | Concrete findings, holds or approvals and verification of corrections. It does not repair its own findings by silently rewriting a submission. Source-first work begins before reading the proposal or prior drafts where feasible. |

## Deterministic hybrid workflow

Name future jobs after their public capability and scope. External triggers admit work. Each producing operation owns compatibility, validation, persistence and retrieval. Consumers receive resolved artefacts without choosing between acquisition and reuse. A changed dependency alone schedules nothing. Use the [validity, compatibility and acceptance convention](ai_architecture_standardisation.md#validity-compatibility-and-acceptance) at each handoff. Report business intent and metadata-only outcomes through ActivityMonitoring.

### Specialist submissions and downstream decisions

- **Validity.** Before persistence the specialist operation enforces its scoped submission contract, including required evidence, source and cut references and output constraints. A rejected response creates no successful submission. Failed attempts remain operational. Immutable input manifests can identify retained sources without copying them.
- **Compatibility.** On invocation the producer compares the requested source material, cut, exact relevant dependencies and specialist policy. Reuse a matching submission, including one that has never reached publication. If the scope changes, supersede affected work without rewriting history. Unaffected specialists retain their results.
- **Acceptance.** Synthesis trusts persisted submissions and checks its own composition requirements. Each consumer verifies applicability and ownership. Consumers need no general defence against direct database corruption. Publication checks approvals, dependency versions and freshness before establishing authority.
- **Editorial approval.** Review the exact contribution, plan or draft required at that gate. Approval does not transfer to a regenerated version, even with identical inputs. Keep the previous accepted knowledge and brief available until replaced.

For example, an editor can reject a draft for omitting a competing reading. Retain the valid underlying analyses and the finding. Record the finding as a changed composition input. Keep the rejected draft, recompose from compatible submissions and seek approval of the revision. Retrying the unchanged draft cannot satisfy the finding. Failed synthesis, editorial rejection and a failed publication transaction each leave valid specialist submissions reusable. Only a changed requirement that makes an input incompatible calls for replacement of that input.

### Selective processing and scheduling

If a future specialist processes evidence incrementally, it owns the decision to use earlier conclusions. Require compatible inference policy, model and evidence. Without that provenance, reconstruct from the specialist’s full eligible evidence when next invoked. Keep unrelated specialists’ compatible results and reuse upstream work after editorial or publication changes. Store the new interpretation and its references without copying immutable inputs. A policy release by itself schedules nothing.

Keep intermediate work when it merits separate review, preserves costly evidence or decisions, or enables independent reuse. Examples include a scoped specialist submission, a synthesis reused by several briefs and the exact plan under review. Rebuild cheap deterministic input packets as needed. Introduce shared infrastructure only where implementation demonstrates a common need.

Design scheduling in Increment 7 around Film Analysis tasks and their demonstrated dependencies. The film or cut provides stable ownership for specialist and review artefacts. Exact dependency links preserve lineage across revisions. Film Analysis owns domain readiness, outstanding editorial obligations where needed, validation, selective recovery and acceptance. GoodJob owns scheduling and execution attempts. Correlate native inference telemetry with the owning operation. A step can run deterministically or use one or more model invocations. The step's own checks establish whether it has completed successfully.

Film Analysis can expose distinct capabilities for evidence preparation, specialist work, editorial review and publication. Each public operation resolves its inputs and passes eligible shared evidence or compatible contributions explicitly to the operations it coordinates. Colocate internals with their capability. Film Analysis owns the readiness, dependencies, editorial holds, correction routing and accepted outcomes. Design its intake, evidence models, scheduling, review and publication alongside the hybrid workflow in Increment 7. The same domain contracts support Codex-assisted, RubyLLM, deterministic and human contributions. [Shared artefact and orchestration conventions](ai_artefact_implementation_plan.md#d5--film-analysis-extends-the-same-conventions) · [Film Analysis architecture](ai_architecture_standardisation.md#film-analysis-workflow)

```mermaid
flowchart TD
    CH["Independent chronology"] --> RE["Research source readiness"]
    RE --> CU["Evidence curation"]
    CU --> CR["Curated evidence readiness"]
    CR --> ST["Story"]
    CR --> CA["Character"]
    CR --> HE["Horror encounters"]
    CR --> HC["Horror construction"]
    ST --> EX["Whole-film horror experience"]
    CA --> EX
    HE --> EX
    HC --> EX
    CR --> EX
    EX --> PL["Editorial plan"]
    CU --> SR["Independent source-first review"]
    SR --> PA["Review exact plan and approve or hold"]
    PL --> PA
    PA --> CO["Compose exact approved plan"]
    CO --> RR["Render and final independent review"]
    RR --> PU["Publish brief linked to accepted knowledge revision"]
```

Verify research source readiness before evidence curation and curated evidence readiness for the relevant scope before dependent specialist analysis. Independent source-first review can start on eligible material before the outline is available. Editorial review gates the exact plan and the final draft separately. Film Analysis promotes a coherent accepted knowledge revision through its domain action, and publication uses the accepted revision identified in the brief.

- **Readiness and state.** Record the film/cut, scope, role, allowed tools and model or executor policy, schema and prompt versions, evidence and approval versions, and exact input identities or digests. Persist domain readiness, editorial holds and immutable submission history as needed. Record execution correlation through ActivityMonitoring and GoodJob. Readiness applies only within an authorised run. Agree the actor, scope, executors, spending ceiling, handling of uncertain calls, stop conditions and resumption authority before dispatch. Bound the queue within that agreement. An available dependency cannot authorise catalogue processing. Independent eligible tasks can proceed without a film-wide barrier.
- **Common intake.** Codex-assisted roles receive scoped packets and return structured submissions. RubyLLM-backed, deterministic and human contributors can supply validated results through the same intake contracts. Validate payload and referenced versions before considering acceptance. Preserve submissions, findings and explicit approvals regardless of later supersession. Native telemetry records model invocations. Film Analysis persists validated submissions and task and editorial decisions. Each consumer applies its own acceptance rules to the resolved versions.
- **Recovery and stale inputs.** Distinguish a retried task or model attempt from a new proposal. Define duplicate delivery and idempotent effects at submission, scheduling and promotion boundaries. Check current dependency versions and expected heads before approval or publication. A superseded approval may be replayable for audit while remaining ineligible for current publication.
- **Corrections and compatibility.** Route findings to the earliest owner capable of supplying the missing support. Track changed chronology, sources, claims, scope, paragraphs and approvals by exact version. Selectively reopen affected work where dependency impact is provable and record the proof and any reviewer confirmation. If cut, interpretation, scope or authority changes and impact remains uncertain, reopen conservatively. Compare representative selective revalidation against a full check.
- **Operational evidence.** Record ready/queue/start/finish times, tool and slot waits, blocked/rerun causes, correction and acceptance events, role settings and measured usage and cost. Separate Codex allowance and unmeasured consumption from provider-reported usage, and compare cost and time per accepted brief. Keep trace privacy and reporting outside editorial authority.

Film Analysis owns any reconciliation prompted by changes to sources, policies or instructions. Use recorded provenance to identify which steps and accepted revisions need review. Authorise historical processing explicitly and retain current published knowledge and briefs until replacement meets the relevant acceptance and publication checks. [Domain-owned reconciliation](ai_architecture_standardisation.md#domain-owned-ai-reconciliation)

## Model and executor selection

Evaluate which responsibilities suit deterministic Ruby, judgment models, generative models or specialist research capabilities. Consider JEV for classification, evidence assessment, semantic validation, information preservation and conditional routing. Test whether a judgment can establish when generative reasoning is needed and narrow what a later specialist receives. Reconsider Perplexity for source discovery and evidence collection. During local Codex-led editorial work, compare RubyLLM-backed specialists and judges with Codex-assisted execution under the same submission contracts.

Choose models and allocate responsibilities after comparing quality, reliability, evidence fidelity, cost and execution duration on representative cases. These are candidates for evaluation. Provider selection and responsibility allocation belong to Film Analysis implementation.

## Validation and rollout

Develop Film Analysis instrumentation with the workflow through the shared OpenTelemetry pipeline. Use both the four-film pilot and fifty-film validation pool to learn Honeycomb and establish queries for execution efficiency, including time spent queued or waiting, step latency, repeated work, usage and cost per accepted brief. Use observed failure and recovery patterns to decide which queries should become reusable boards or operational alerts. Keep private evidence and model payloads out of telemetry. [Application observability direction](ai_architecture_standardisation.md#production-observability)

### Four-film validation gate

Rebuild **Zombieland**, **World War Z**, **Annihilation** and **one genuinely unfamiliar film** from scratch. Verify the unfamiliar title by title, aliases and year against the dated experiment inventories, original package manifests, historical runs, earlier examples and independent review. Do not pick it by memory or treat any of the three named titles as a blind holdout. The earlier named briefs may be used for comparison after reconstruction; preserve independent role evidence and avoid carrying forward old prose, assumptions or labels.

| Film or check | What it tests |
| --- | --- |
| Zombieland | Independent and substantively used origins near the floor, character accessibility, and comic/action treatment of horrific material. |
| World War Z | Released-cut scope, actor/action/consequence chains and dependency-aware correction across specialties. |
| Annihilation | Timeline and source ambiguity, neighboring horror forms and film-wide relevance without numeric caps. |
| Unfamiliar film | Same evidence, coverage, independence and review standards without inherited classifications or a known target. |
| Archived regressions | Premature dispatch, derivative origins, apparently covered but missing causal actions, curation loss, merged or inaccessible character/encounter contributions, unrelated exact passages, duplicate IDs, overlapping forms, superseded approvals and unresolved findings. Compare selective and full revalidation on representative changes. |

Require all four results to pass editorial quality, evidence completeness and source independence, analytical distinctness, information accessibility and exact publication lineage. Verify architecture through persistent state, isolated contexts and common intake, exact approvals and selective dependency replacement. Test unsuccessful synthesis, editorial rejection and failed publication separately. Verify zero repeat calls for compatible committed specialist submissions and intact publication history in each case. Exercise corrections with changed requirements separately. Account for any response lost before commit as a potentially billable attempt. Track throughput, first-pass results, waits, revised work, and measurable usage and cost per accepted brief. Verify that each film passed both readiness checkpoints and record zero dispatches below the applicable checkpoint. Explain any repeated work with unchanged inputs and distinguish fixed tooling effort from recurring cost. Faster output with thinner support or reasoning fails validation. Require independent review and owner acceptance before proceeding. Keep regression artifacts and raw sources in the [private archive](ai_and_film_analysis_references.md#private-film-analysis-archive).

### Fifty-film validation and future Registry integration

Proceed to the **50-film validation pool only after all four pilot films pass**. Defer actual quality attribution experiments to that pool. Compare JEV using a published brief, structured accepted knowledge, or both, with the evidence/edition and coverage qualifications preserved. Registry owns the separately funded attribution experiment. Later reattribution against accepted analysis and updated vocabulary requires its own approval, workflow and budget. Existing initial assignment excludes films with an accepted set. The eventual attribution model distinguishes **up to 15 defining scorable qualities** from additional **unscorable qualities** that support situational discovery. The limit is a future Registry decision for that attribution model. It changes neither the current category-based quality assignment policy nor the Film Analysis 27-form screen.

### Production automation

After workflow validation, explicit funding and approval of sustainable execution costs, generate the production knowledge catalogue from newly accepted revisions. Introduce GoodJob-backed automated execution, durable recovery, monitoring and targeted refresh. Connect film imports to separately agreed durable domain events, with clearly owned publish and subscribe tasks and explicit event semantics. Reuse hybrid domain contracts, specialists, persistence and workflow definitions. Keep rendering and publication checks in the production path. Review operational limits and approval before scaling or seeding production.

## Outstanding design decisions

- Specify the stable film and cut identity relationship, relational and structured-document boundaries, immutable revision membership, current pointers, and the read and authorization interface Registry will consume.
- Agree source licensing, content capture, retention, correction rights, archive references and legacy development compatibility. Preserve the archived development corpus and its recovery path independently of new publication.
- Define the exact submission, review and acceptance contracts, readiness checks, recovery semantics and dependency evidence needed for selective revalidation. Choose implementation primitives from demonstrated workflow needs.
- Resolve the unfamiliar pilot title from the inventories and agree the pilot cut records, approved tools, execution budgets, usage reporting and assessment criteria before starting generation. The 50-film pool, attribution experiment and production cost limits have their own later gates.
