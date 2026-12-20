# Glutton implementation plan

## Current progress

The personal horror discovery loop is available. Guests can find and rate films, retain Watchlist and Watched activity, and confirm an account. Registered viewers get Glutton Profile and private rating history. Recommendations use current applied scores. Registry imports and inspects canonical content. Home summarises private activity. [Product requirements](product_brief.md#71-available-and-retained-capabilities)

## AI standardisation and Film Analysis

Increments 1A, 1B, 2, 3A and 3B are complete. Registry and Ratings use native RubyLLM judgments and shared metadata-only OpenTelemetry. PR #222 simplifies transport and accounting across the three migrated workloads. [Registry verification](ai_maintainer_reference.md#increment-3a-verification) · [Ratings verification](ai_maintainer_reference.md#increment-3b-verification)

PR #218 removed deployment-triggered reconciliation. CI-gated automatic web and worker deploy and the ordinary migration path remain in use. [On-demand operation](assessment_reruns.md#assessment-policy-changes)

Increment 3C migrates Glutton Profile synthesis to native RubyLLM with existing policy compatibility and chronological acceptance. The maintainer accepted hosted verification for all three native workloads and its documented evidence limits. The legacy diagnostic retirement removes the separate SDK and exporter while preserving historical Foundation records. [Hosted verification](ai_maintainer_reference.md#increment-3c-hosted-verification) The [standardisation plan](ai_architecture_standardisation.md#implementation-sequence-and-verification-gates) owns forward-only policy versions, the remaining increments and their gates. The [Film Analysis plan](film_analysis_proposal.md#validation-and-rollout) owns the future workflow and editorial validation.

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
