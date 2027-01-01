# Glutton implementation plan

## Current progress

The personal horror discovery loop is available. Guests can find and rate films, retain Watchlist and Watched activity, and confirm an account. Registered viewers get Glutton Profile and private rating history. Recommendations use current applied scores. Registry imports and inspects canonical content. Home summarises private activity. [Product requirements](product_brief.md#71-available-and-retained-capabilities)

## AI standardisation and Film Analysis

The RubyLLM migration is complete through Increment 3C. Registry attribution, Ratings scoring and Glutton Profile synthesis run through native RubyLLM in production. The maintainer accepted local and hosted verification and the documented evidence limits. The legacy diagnostic, direct OpenAI SDK and active Langfuse integration have been retired in production. Historical Foundation records remain available. [Production closeout](ai_maintainer_reference.md#production-retirement-and-migration-closeout)

PR #218 removed deployment-triggered reconciliation. CI-gated automatic web and worker deploy and the ordinary migration path remain in use. [On-demand operation](assessment_reruns.md#assessment-policy-changes)

Original Increments 4 and 5 are delivered together as Slices 4A–4E. Slice 4A is complete. Its approved baseline specifies public orchestration, independent artefact ownership and atomic acceptance, including equivalent journals across the full Profile lifecycle and recovery through existing domain requests and GoodJob. Preserve business history and useful new results. Retire obsolete processing only after proving equivalence and recovery. Registry attribution (4B) is deployed. Each film has its own assignment job and successful results persist independently. The [production cutover](operations/registry_attribution_cutover.md#production-outcome) preserved existing memberships as observed sets and retired legacy processing after verification. Catalogue-wide reattribution remains deferred. Ratings scoring (4C) is deployed. Judge-defined journal and Profile batches feed independent assessments. Each assessment resolves the source and determination used for scoring. The current set supplies authoritative members. The [two-stage production cutover](operations/ratings_scoring_cutover.md#production-outcome) preserved scoring history and job state, corrected source labels and retired legacy processing after verification. [Glutton Profile and naming (4D)](operations/profile_cutover.md#production-outcome) deployed successfully. Profile inference persists independently. Synthesis projects a revision in memory and publication commits any scoring obligation. Observed revisions preserve their original citations.

**Slice 4E is ready for maintainer review.** The corrections cover Profile error handling, request ownership, conditional Judge configuration, trust in validated judgments, attribution outcomes and naming. [Cross-workload verification](ai_artefact_implementation_plan.md#8-slice-4e--cross-workload-verification-and-closeout) credits the unchanged cutovers. Increments 4 and 5 remain open until the maintainer accepts the implementation and evidence. Every AI review distinguishes [validity, compatibility and acceptance](ai_architecture_standardisation.md#validity-compatibility-and-acceptance). Conventional AI evaluations (6) and Film Analysis (7) remain separate subsequent increments. [Agreed specification](ai_artefact_implementation_plan.md) · [Cutover design](ai_artefact_cutover_design.md) · [Film Analysis](film_analysis_proposal.md#validation-and-rollout)

## Delivery order

Registry seed loading and read-only inspection are implemented. Deferred Registry work follows the agreed dependency order. Start with authorised manual edits to definitions, category settings and existing associations, then the manual source refresh workflow, then explicit comparison and reviewed application of suggestions. Future scheduling remains a separate decision. [Registry lifecycle](film_quality_requirements.md#admin-review-and-source-maintenance)

The earlier [Phase 2 foundations](product_brief.md#phase-2-foundations) direction includes a [public roadmap and private feedback](product_brief.md#public-roadmap-and-private-feedback), Discovery candidate consideration and action history. These remain recorded as committed direction with delivery priority and interaction details open. This plan does not change their order or promote other discovery proposals.

## Public launch checklist

- Confirm the deployed Terms of Service and Privacy Notice versions, registration/footers and recorded receipts against the active policies. A source locale alone does not prove publication or receipt behavior. Preserve earlier receipts.
- Confirm handling of outstanding Community reports and the retained public contact. [Moderation procedure](operations/community_moderation.md) · [Historical public-release readiness issue #191](https://github.com/adambelton/glutton/issues/191)

### Follow-up and conditional work

- Build scheduled TMDB refresh and agree retention for copies in evaluations, backups and exports before the oldest data reaches six months. Verify actual fetch dates and copies when planning the post-launch work. [TMDB refresh pipeline #109](https://github.com/adambelton/glutton/issues/109) · [Retained copies #186](https://github.com/adambelton/glutton/issues/186)
- Implement and rehearse the TMDB access-loss fallback after launch. Preserve members’ saved film activity, verify which features work without TMDB, and qualify a replacement route. [Access-loss fallback #194](https://github.com/adambelton/glutton/issues/194)
- Clarify how Admin Wikipedia excerpts were prepared. [Wikipedia attribution #187](https://github.com/adambelton/glutton/issues/187)
- Confirm recurring expired-account cleanup in production, and agree the full recovery window before changing deletion-log expiry. [Account cleanup #192](https://github.com/adambelton/glutton/issues/192) · [Deletion log #119](https://github.com/adambelton/glutton/issues/119)
- Keep production at one web process and one instance while request counters live in process memory. Verify shared counters before scaling either. [Shared counters #193](https://github.com/adambelton/glutton/issues/193)
- Revisit the TMDB terms before adding donations. Support Glutton remains follow-up work, including possible Open Collective and podcast information. No funding or outreach decision follows from preserving the idea. [Support Glutton #159](https://github.com/adambelton/glutton/issues/159)

Verify the signup fallback when the original pending browser session is missing. An already-issued confirmation email can still provide a successful path even when the signup page cannot find that session. [#136](https://github.com/adambelton/glutton/issues/136)

## Product discovery

Explore future capabilities under [the product criteria](product_brief.md#73-evaluating-prospective-capabilities). Collective use of private observations still requires agreement on analytical validation, architecture, disclosure, processing and previously collected information.

## Retained Community implementation

Community access and alert delivery remain disabled. Identity closure and restore replay and historical moderation duties still depend on the retained records. [Architecture and lifecycle](community_niche_requests_architecture.md)

## Release follow-up

Render auto-deploys the web and worker after main CI. Ratings policy reconciliation is an individually authorised operator action. [Release checks](operations/third_party_services.md#production-deployment-validation) · [Ratings reruns](assessment_reruns.md#assessment-policy-changes)

The retired GitHub Actions production environment and its entries have been removed. The associated Render API key remains active pending a separate revocation decision. [Operational record](operations/third_party_services.md#retired-deployment-receipts)
