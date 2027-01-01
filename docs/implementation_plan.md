# Glutton implementation plan

## Current progress

The personal horror discovery loop is available. Guests can find and rate films, retain Watchlist and Watched activity, and confirm an account. Registered viewers get Glutton Profile and private rating history. Recommendations use current applied scores. Registry imports and inspects canonical content. Home summarises private activity. [Product requirements](product_brief.md#71-available-and-retained-capabilities)

## AI standardisation and Film Analysis

The RubyLLM migration is complete through Increment 3C. Registry attribution, Ratings scoring and Glutton Profile synthesis run through native RubyLLM in production. The maintainer accepted local and hosted verification and the documented evidence limits. The legacy diagnostic, direct OpenAI SDK and active Langfuse integration have been retired in production. Historical Foundation records remain available. [Production closeout](ai_maintainer_reference.md#production-retirement-and-migration-closeout)

PR #218 removed deployment-triggered reconciliation. CI-gated automatic web and worker deploy and the ordinary migration path remain in use. [On-demand operation](assessment_reruns.md#assessment-policy-changes)

**Increments 4 and 5 are complete.** The maintainer accepted Slices 4A–4E. The [production closeout](ai_artefact_implementation_plan.md#production-verification) records the deployment, verification and accepted limits. The [decision matrix](ai_artefact_implementation_plan.md#11-decision-traceability-at-completion) covers the nine corrections and the evidence for each architectural decision.

- [Registry attribution](operations/registry_attribution_cutover.md#production-outcome) accepts an initial set after independent judgment and selection. Existing memberships were preserved as observations. Catalogue-wide reattribution remains deferred.
- [Ratings scoring](operations/ratings_scoring_cutover.md#production-outcome) resolves journal evidence before any required Profile judgments. The assessment records the evidence decisions. The current set supplies authoritative scores and superseded sets preserve history.
- [Glutton Profile](operations/profile_cutover.md#production-outcome) retains complete inference snapshots. Synthesis projects publication fields in memory. A new revision commits with its scoring obligation. Equivalent journals can preserve the original publication and citations.

**Next is Increment 6, conventional AI evaluation.** [Increment 7, Film Analysis](film_analysis_proposal.md#validation-and-rollout), follows separately. Both remain planned. The [standing conventions](ai_architecture_standardisation.md#validity-compatibility-and-acceptance) and [service contracts](ai_artefact_cutover_design.md#explicit-orchestration) guide subsequent work.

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
