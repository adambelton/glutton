# Glutton — Product Identity & Positioning

**Status:** Governing product direction  
**Updated:** 2 December 2026

## Current product direction

Glutton is a personal horror discovery platform. It helps people understand what they enjoy about horror and find more films that deliver the experiences they value. This includes making sense of films already watched, exploring unfamiliar experiences and giving people ways to express their own relationship with horror.

Private ratings and film observations, the Glutton Profile, personalised recommendations, and the Watchlist and Watched views are the available foundation. The [product brief](product_brief.md#72-areas-for-product-discovery) describes ways Glutton could develop that foundation. The [implementation plan](implementation_plan.md) records what is available, disabled or agreed for delivery.

Glutton should help viewers express their knowledge, preferences and experiences in the places they already create and share. The resulting content can be useful outside Glutton without a hosted copy. Social interaction belongs outside Glutton. The former direction of hosting collaborative horror discovery and discussion has been retired. The [historical Community brief](community_niche_requests_architecture.md) and [retained architecture](community_niche_requests_architecture.md) document the previous design and the implementation retained for lifecycle and maintenance purposes.

## Complementary capabilities

- **Preference intelligence** helps people understand their horror tastes.
- **Experiential discovery** helps people find and explore horror through qualities and experiences they value.
- **Personal expression** helps people articulate and communicate their knowledge, preferences and viewing experiences.

These capabilities should reinforce one another. Understanding a preference can suggest what to explore next. Exploring a library can help someone explain or recommend films. Preparing a comparison or collection can reveal distinctions that sharpen their understanding of horror. Personal expression builds on the viewer's library, ratings, observations and Glutton Profile, as well as shared experiential film knowledge. [Exploratory examples](product_brief.md#personal-expression)

## Governing principles

- **Personal utility.** Each feature should deliver its core value to an individual regardless of how many other people use Glutton. The product should be worth developing for a single active user. The founder's needs as a horror enthusiast and software engineer are a meaningful source of product and operational requirements.
- **Personal understanding.** Recognising a preference, including one a viewer had never articulated, is a valuable outcome in its own right. Help people notice and question patterns in their own experience, with optional notes adding context to what ratings can show.
- **Personal expression without hosted social interaction.** Help people articulate and share their horror knowledge, preferences and experiences through activities they already value. Social interaction takes place wherever they choose to share.
- **Intrinsic value before knowledge acquisition.** An activity should be useful, enjoyable or meaningful to the viewer independently of the evidence it generates. Enjoying a game or making a collection is a valid outcome in its own right.
- **Individual utility, collective improvement.** Ordinary personal use should help the individual understand their taste and can improve Glutton's knowledge of films and their experiential connections. Journaling remains foundational. Comparisons and other reflective activities may provide additional evidence. Glutton must be useful to one active viewer, with broader, independently supported evidence improving discovery for everyone.
- **Software as leverage.** The user is the protagonist and the software is leverage, the founding principle of Protagonist Software Products. Help people understand, discover, create and communicate in pursuit of their own objectives.
- **Experiential discovery.** Describe films through the qualities and experiences they offer. Genre, popularity and aggregate ratings can provide context. Give viewers increasing control over which qualities matter when they evaluate, compare and find films. Personalised recommendations are one way to discover horror alongside deliberate exploration.
- **Privacy and individual control.** Personal information, ratings, observations, profiles and discovery activity are private by default. Viewers control what they disclose and how they share it.
- **Shareability without dependency.** Personal artefacts should serve the person who creates them. Optional external sharing can extend their usefulness. An artefact's primary value should stand on its own, including when the viewer keeps it private. Explore formats that suit the destination, including self-contained exports and read-only links where helpful. Voluntary sharing of useful artefacts is Glutton’s primary route to organic acquisition.
- **Independence from social engagement.** Social graphs, followers, discussion threads, messaging, activity feeds and endorsements are outside the product's scope. Established horror communities are complementary. Judge the product by the quality of personal insight and discovery, including whether people find films that deliver experiences they value. Session length and social activity are outside these success measures.
- **Sustainable ownership.** Concentrate independent development and operating effort on film knowledge, personal preference modelling and discovery. Keep complexity and costs proportionate to the value those capabilities deliver.
- **Accessible discovery.** Welcome casual viewers and longtime horror enthusiasts. Help people act on their curiosity without requiring specialist terminology, extensive film knowledge or a journal.

A purposeful short session can be a success. Glutton may communicate progress or belonging through a shared interest in horror, using reliable non-identifying context. That shared identity does not require hosted interaction, a public activity record or a social obligation.

## Film knowledge and personal preference

Personal film observations have two product purposes. They help Glutton understand an individual's horror preferences and develop collective knowledge of films and the experiential relationships between them. Personal observations are the primary source of user-contributed film knowledge. Comparisons, selections and other reflective activities may add evidence when interpreted in context. They supersede the former reliance on public Film Debriefs. Existing classifications and any accepted knowledge from earlier contributions are retained.

External sources give Glutton a starting point. Plot descriptions and conventional metadata can miss what watching a film feels like and how that experience connects it to films with different stories or genres. Independent observations can reveal atmospheric, emotional and psychological qualities, how a quality manifests, how qualities interact and where viewers have recurring or divergent experiences. The goal is richer experiential connections that serve every discovery mechanism, including deliberate searches that use no personal profile.

Private source observations, derived personal preferences and collective film knowledge have different purposes and access rules. Collective analysis should preserve uncertainty, differences in experience and the strength and independence of the evidence. A viewer's enjoyment or dislike describes their reaction. It does not settle whether a film has a quality or whether someone else will experience it the same way. Account for bias introduced by who uses Glutton and who chooses to write notes.

The current application uses private notes for the viewer's own assessment, Glutton Profile and recommendations. The v2 policies disclose possible future analysis of patterns across notes. Before introducing that processing, settle how it will work, how to treat existing observations and what disclosure and processing arrangements it will require. Derived film knowledge must protect private notes, identities and identifiable preferences. Explicit sharing of an original observation remains the viewer's choice. [Evidence and privacy requirements](product_brief.md#611-experiential-film-knowledge-and-personal-evidence)

## Product positioning

**Category:** Personal horror discovery platform.

**One-line proposition:** Discover more of what you love about horror.

**Short description:** Rate the horror films you watch, keep private notes and a personal film library, and discover films through recommendations shaped by your tastes.

**Brand expression:** *Glutton. Time to feed.* The name evokes an appetite for watching, exploring and discovering horror. Public language should describe what viewers can do today and use the genre's experiences to give it character.

## Voice and tone

Use accessible, personal, confident and restrained language. Recognise that people can enjoy the same film for different reasons. Welcome viewers without asking them to adopt an identity or prove their knowledge. Prefer concrete examples over specialist vocabulary or exaggerated claims. Let any playfulness come from the subject rather than forcing horror-themed names onto ordinary controls.

## Sustainable growth and commercial independence

### Product-led growth through personal expression

Glutton's primary marketing and user acquisition strategy is to build useful and enjoyable personal capabilities that can produce shareable artefacts. People should have their own reason to create and share, such as recommending films, expressing a preference, contributing to a discussion elsewhere, making editorial content or sharing their game results. Discovery of Glutton follows from the usefulness of what they made. People get the full personal benefit even if they keep everything private.

Useful personal tools help people express themselves. Some choose to share the results, which can introduce interested people to Glutton. As those people find personal value, their ordinary use can provide more evidence about films and how they relate. Better-supported experiential film knowledge can then improve personal discovery and the tools people use to express themselves. This is a potential reinforcing relationship. Glutton should succeed for an individual regardless of audience size or participation.

Established horror communities, creators, reviewers, podcasts, publications, film clubs and festivals are places where useful artefacts can reach relevant audiences. Creator outreach, Reciprocal Referrals and editorial initiatives support that purpose by introducing people to capabilities or outputs they can use. Reciprocal Referrals currently supports referral capture, signup attribution and administration. The former public badges are disabled. How to offer reciprocal value in personal discovery remains open. The strategy should work independently of paid advertising, continuous founder-led promotion and internal social engagement. Social interaction takes place wherever viewers choose to share.

Credit Glutton and give interested recipients a clear way to find it while preserving the artefact's usefulness in its destination. Use a self-contained format when the recipient can benefit from it as shared. Viewers choose what to share and when. [Artefact design](product_brief.md#selective-sharing) · [Prioritisation criteria](product_brief.md#73-evaluating-prospective-capabilities)

#### Promotional imagery and attribution

Use appropriately licensed photographs or stock, product screenshots, or human-designed graphics for Glutton promotion. Do not use generative AI imagery for promotional content. Respect the destination community's rules and credit photographers and other creators, including where attribution is optional. Use film media in artefacts only within its rights and attribution boundaries. This policy concerns imagery and provenance. Analytical AI and composition of shareable outputs from rights-cleared assets are separate activities.

Use recognisable Glutton branding as attribution. Recognition can grow without an immediate click or a trackable acquisition. Creator outreach, Reciprocal Referrals and editorial activity remain complementary approaches under their own approvals. Specific channels, integrated links or new marketing activities need separate agreement.

### Evaluating growth

- Do viewers find artefacts useful enough to create voluntarily?
- Do they choose to export or share them?
- Do shared artefacts introduce new people to Glutton?
- Do those people subsequently get meaningful personal value from Glutton?
- Does more ordinary personal use contribute to better-supported experiential film knowledge?

Assess these questions with methods that respect privacy and the viewer's choices. Avoid intrusive tracking. Time spent, sharing volume and engagement frequency are outside the success criteria in themselves. The questions describe how to evaluate the strategy. Measurement design remains open.

### Commercial independence

The product can be successful at a small scale. Covering recurring costs and, if justified by dependable revenue and reserves, supporting full-time founder work remain ambitions without a deadline or forecast.

Aligned sponsorship remains the preferred commercial avenue to explore before paid user features. Voluntary contributions, clearly disclosed affiliate links and optional paid capabilities remain possibilities. Core journaling and personalised recommendations should stay accessible without payment. Assess opportunities against real usage, operating costs, contractual terms and partner demand.

- Glutton retains editorial and technical control. Sponsorship and affiliate arrangements cannot buy altered film knowledge, a higher match score or recommendation placement.
- Protect private notes, ratings, profiles and account data. Glutton does not sell personal data or share private activity with commercial partners.
- Disclose sponsorship, commissions and commercial collections. Use restrained acknowledgements and avoid conventional banner, pop-up or programmatic advertising.
- Financial support gives no preferential treatment in matching. Glutton can decline or end relationships that conflict with its principles.
