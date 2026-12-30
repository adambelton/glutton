# Horror Film Discovery — Product Brief

**Status:** Project kickoff / product definition  
**Date:** 18 October 2026 (updated after product and architecture discussion)  
**Updated:** 2 December 2026 — Personal horror discovery  
**Working title:** Glutton (provisional; naming and domain purchase deferred until after MVP)  
**Audience:** Product owner and implementation/architecture collaborators (including Codex)

## 1. Vision

Glutton is a personal horror discovery platform. It helps viewers understand what they enjoy about horror, including preferences they have yet to recognise, and discover films through the qualities and experiences they value. Glutton should help viewers put that understanding to work in discovery and express their preferences, knowledge and experiences in their own terms. Recommendations are one way to act on what they learn. [Governing product principles](glutton-product-identity.md#governing-principles)

A viewer rates films and may optionally describe, in their own words, why they enjoyed or disliked them. Ratings alone reveal recurring positive and negative patterns across film **qualities**; optional **film notes** supply more specific information. The system maintains a taste profile built only from what the viewer has actually expressed, and uses it to reinterpret rating history. Together these inform recommendations, explanations and an evolving understanding of personal taste.

Private ratings and notes support reflection independently of recommendations. Ratings, notes, profiles and Library activity are private by default. Glutton should support the ways viewers already express themselves, including when they choose to share outside the platform. Social interaction takes place outside Glutton. Optional sharing of selected personal artefacts is an area for product discovery.

The product should be enjoyable even before its recommendations become useful: reflecting on horror should be interesting in its own right. Horror means more than fear: people might enjoy performers, decade-specific aesthetics, folklore, extreme violence, imaginative effects, quiet atmosphere, narrative structure, humour, themes or any other distinctive characteristic.

**Primary engagement goal:** After watching a horror film, a viewer thinks, “I need to write my Glutton notes.” Build toward becoming part of their post-film ritual, regardless of whether Glutton recommended the film or they discovered it elsewhere. Discovery remains the core promise; journaling gives viewers an ongoing reason to return and supplies richer context for future discovery.

Writing should offer immediate value: making sense of a reaction, preserving an experience, or noticing how a response changes on rewatch. That value must not depend on waiting for AI assessment, a profile update or the next recommendation. Profiles and recommendations give the reflections further value over time.

**Core proposition:** Discover horror through the things you love about horror, not simply the films you have already watched.

**Project ambition:** Build an independent enthusiast product with real users in production, a distinctive experience and a committed audience. It is first a personal engineering and product-learning project, not a venture pursuing rapid scaling or commercial growth. Ideally, it becomes self-sustaining. A future acquisition by a film-discovery company (for example, JustWatch) is a possible upside, **not** a product requirement, exit plan or justification for changing priorities.

**Learning goals:** Use the project to reinforce domain-driven design, PostgreSQL performance, and managing domain complexity with Ruby on Rails. These goals should inform deliberate design and measurement without requiring unnecessary infrastructure or abstractions.

Glutton supports a non-linear horror viewing lifecycle. A viewer may discover possibilities, organise a collection, select what to watch, watch or rewatch, reflect, recall a film or a viewing occasion, understand a preference, or express an insight. Each activity should stand on its own. A person who already owns a film or knows what they want to watch can still benefit from Glutton.

## 2. Users and principles

**Initial audience:** Individual horror enthusiasts who enjoy discovering films and thinking about why particular films resonate with them. The initial catalogue and vocabulary focus deliberately on horror; expansion beyond horror is optional, not an assumed goal.

The [governing principles](glutton-product-identity.md#governing-principles) apply to the whole product. These additional rules guide ratings, evidence and film knowledge.

- **Personal enjoyment, not objective merit.** The rating records a viewer's own reaction, not whether they consider a film artistically good. A separate artistic-quality assessment is deferred.
- **Expressions are optional, and the user's words come first.** Ratings must yield useful recommendations on their own. No forced checklist of observations; film-specific prompts may inspire writing, but are not classification options the user must choose.
- **Infer from patterns; learn from expressions.** Ratings accumulate positive and negative evidence when qualities recur across films. Expressions provide explicit context that can change how earlier ratings are interpreted. Never turn inferred patterns into supposed user expressions.
- **Compounding understanding, cost-conscious refresh.** New understanding can improve interpretations of older ratings, but full recalculation need not follow each expression. Separate changed input, meaningful changes to the taste profile, and eventual recomputation.
- **Reflection should feel worthwhile.** Make it easy to find the film just watched, record a rating, write meaningful notes and save without unnecessary interruption. Thoughtful prompts, comfortable writing and editing, and reliable saving support the post-film ritual. Notes remain optional; encourage specific personal reactions without requiring a formal review or a minimum length. A separate conversational interface is a possible future experiment, not a core product requirement.
- **A journal worth returning to.** Revisiting notes should help viewers remember past experiences and reflect on changed reactions after a rewatch. Judge engagement in relation to successive film watches and voluntary returns to the journal; daily activity alone does not establish that the ritual is forming.
- **Useful before clever.** Start with a coarse, comprehensible quality vocabulary and simple matching; increase granularity only when results justify it.
- **Interpretations are provisional.** Viewers' tastes may evolve, and film interpretations may differ. Retain original expressions and analyses so classification can be revisited.
- **Traceability and visibility.** When film information and qualities are exposed to viewers, preserve source context and give people a way to report inaccuracies. Classification can stay internal, with explanations grounded in the evidence that drove the result.
- **Reusability and cost discipline.** Source context and accepted film qualities should be reusable; user interactions should not require unnecessary expensive model calls.

### Accounts and privacy

Start visitors in the ratings experience and let them use ratings, recommendations and their library as email-free guests before registering. Create the temporary identity when personal activity needs saving. Guests and registered users share a revocable server-side session model. Guest sessions are issued without credentials; registered sessions follow successful password authentication. A normal browser-session cookie identifies the guest session across tabs; closing a tab does not end it, and browser restoration may preserve it. Enforce a fixed expiry 24 hours after guest creation, without extending it on activity. Explain that guest progress is temporary and registration keeps it. Expired guests lose access and cannot register to recover their old activity; the retention policy deletes abandoned guest identities and their associated activity. Deletion is eventual, not triggered by browser closure.

Registered accounts use email and password. For an existing guest, registration upgrades their internal user ID so activity is retained. Direct signup requires no guest or user record before confirmation. Store unverified email and password information in a separate pending registration, optionally linked to the existing guest; only verified registration stores an email on a user. Confirmation creates a registered account for direct signup or upgrades its linked active guest. Email confirmation is required to complete registration, rather than an optional step after registration. If someone starts signup and then uses the app as a guest in the same browser, preserve that continuity so confirmation retains their activity. Keep a verification reminder, the registration deadline and the temporary nature of guest activity visible until completion; unconfirmed signup does not make progress permanent. New registrations for an already registered email are rejected with sign-in guidance, without sending another confirmation. Entering an address alone never grants access to existing data. Signing into an existing account requires authentication and does not automatically merge guest activity. Collect no names, demographic details or public profiles. Registered sessions follow Rails authentication conventions without an application-imposed TTL; sign-out, revocation and account deletion end access. Verification uses an explicit confirmation action; merely viewing an email link does not complete registration. Identity provides a bounded cleanup command for expired guests and pending registrations. Deleting an expired guest also removes their sessions and viewer-owned activity while preserving shared films. The proposed 15-minute cleanup schedule remains open.

Use one users table with stable internal IDs for guests and registered accounts; film and preference records reference only those IDs. Guests have no fabricated email or password. Use Rails authentication primitives as the starting point, with application-owned guest and registration behaviour. Resend is the delivery provider for verification and password-reset mail, with local previews and no real sending by default; development can explicitly use Resend for end-to-end verification, while automated tests remain local. This replaces the original magic-link decision.

Password recovery uses an emailed link valid for 15 minutes and an explicit new-password submission. Resetting revokes every existing session and requires fresh sign-in; viewing the link alone changes nothing. Ordinary request responses do not reveal whether the email is registered. Recovery does not merge guest activity or switch another signed-in account.

Ratings, film notes and taste profiles are not published or shared with other users. Keep email out of AI inputs and analytics; filter email, passwords and authentication tokens from routine logs. This setup does not anonymise registered activity after a complete database leak. Separate identity infrastructure and custom email encryption are not initial requirements. Registered account deletion purges sign-in details, sessions and viewer activity from the live database. Copies can remain in existing backups until expiry. Reapply deletions before putting a restored database back into service. Abandoned guests and their activity are deleted.

## 3. Two engagement modes and a personal library

### 3.1 Rate films

Ratings offers a film with options to save a rating, dismiss the prompt, or add the film to the Watchlist. Dismissal removes it from automatic Ratings rotation. Watchlist activity suppresses it through Library events.

The viewer chooses from four ratings:

1. **Brilliant** — strong positive evidence.
2. **Pretty Good** — light positive evidence.
3. **Not For Me** — light negative evidence.
4. **Garbage** — strong negative evidence.

Offer one optional multiline field for the viewer to record what they liked or disliked and why. The viewer can save a rating immediately and return later to add or revise their notes.

Support recording the film the viewer has just watched, including films found outside Glutton, alongside the queue for rating familiar films. The journal should earn the next post-film visit through the value of reflection and preserving the viewer's own words. Notes help explain which qualities mattered in a particular experience and provide context for interpreting the viewer's wider rating history.

Saved notes currently support the viewer's own assessment and Glutton Profile. Their agreed second purpose is to inform shared knowledge of films as recurring patterns emerge across observations. Ordinary private journaling should be sufficient for both purposes. The [draft guide to film notes](ai_and_film_analysis_references.md#private-documentation-archive) records the proposition for future viewer guidance. [Experiential film knowledge and personal evidence](#611-experiential-film-knowledge-and-personal-evidence)

Extreme reactions carry greater weight than mild reactions; numeric weights remain experimental. For MVP, prompts follow the overall rating's sentiment rather than deliberately soliciting mixed positive and negative observations. Preserve what viewers actually write.

For initial automatic admission to the Ratings queue, use descending TMDB vote count as a practical proxy for films a viewer may have seen. Preserve the existing queue order; this signal does not estimate enjoyment or establish that a particular viewer has seen a film.

A possible future entry point, especially for new users, is a grid for selecting films they have already seen. Each selection adds the film to their ratings queue, removes its tile and loads the next film in that position. Users could select as many films as they want before moving into the normal rating interface. Selecting is not itself a rating, and unselected films are not automatically classified as unseen. This is a deferred product idea, not part of the current implementation scope.

Writing prompts may use clearly labelled curated examples. Show a new example on page load or manual request. Film-information links are clearly labelled for spoilers.

### 3.2 Process recommendations

Support useful spoiler-free film information and a trailer where available. Show the strongest positive and negative quality signals on the Glutton Profile even when a viewer has rated films without adding notes. Per-film recommendation explanations are deferred.

A viewer can accept, reject or mark the film watched. Acceptance adds it to the Watchlist through Library. Rejection closes the recommendation. Mark Watched is a Library action that can make the film available for rating. These actions supply no enjoyment scores.

Watchlist and Watched activity suppresses a film from recommendations. Removing a Watchlist entry lets a film be ranked again if its recommendation record existed solely for suppression. Previously recommended films retain their suppression.

### 3.3 Personal library

Library shows **Watchlist** and **Watched** poster grids. Viewers can mark Watchlist films watched, combine rating filters on Watched, and add or revise ratings and notes from Library. Reviewing dismissed ratings prompts or rejected recommendations is open work in their respective domains.

The Library connects choosing a film, watching it and recording a reaction, including films discovered elsewhere. Returning to earlier notes should make the journal useful as a record of experiences and give viewers room to reflect or revise their thoughts. Dedicated comparisons between watches remain a possible later refinement, not a new requirement for the initial release.

The library is a candidate entry point for spoiler-labelled film information and qualities, inaccuracy reporting, and streaming and purchase options. See the implementation plan for currently available Library actions.

### 3.4 Possible future reflection experience

**Exploratory.** Let viewing occasions carry their own memories and observations. A viewer could record multiple dated viewings, distinguish an initial watch from a rewatch and note an occasion's context, changed interpretation or newly noticed moment while leaving the overall film rating intact. Distinguish a film-level reaction from an occasion, an owned copy and a future viewing intention. Support chronological recall, rewatch insight and optional retrospectives. Decide ownership, retention and how to distinguish repeated observations by one person from independent corroboration before using these records as evidence.

A future conversational reflection experience could acknowledge the viewer’s earlier opinions after a rewatch and ask what changed in their interpretation, reaction or circumstances. Keep that exploration optional and preserve the viewer’s choice over any change to a saved rating. Give viewers a useful way to reflect without turning notes into a required questionnaire. Optional prompts can ask what produced a reaction, when it changed or what made one moment different. Preserve the viewer's own words. Explain any later collective use in the relevant workflow only once its processing and treatment of earlier journals have been agreed.

### Ownership of viewer activity

Library owns the canonical viewer–film relationship. Ratings owns its prompts, ratings, notes and taste interpretation. Recommendations owns selection, eligibility and responses. A completed rating publishes viewing evidence that Library consumes to establish Watched state. Acceptance publishes the event Library uses to add a Watchlist entry. The shortcuts for adding to Watchlist and marking watched invoke Library directly. See the [domain event contracts](domain_events.md).

Anonymous previews are illustrative and create no identity or personal queue. A viewer can deliberately start a guest session, keep its activity by confirming an account, or discard it under the same lifecycle rules used for guest expiry. Keep authorised return destinations through entry. Regional vocabulary changes the labels shown to the viewer while saved rating values remain shared. Skipping a Ratings prompt, rejecting a recommendation and suppressing an item after another action are different outcomes. The [Recommendations contract](recommendations_design.md#current-match-and-admission) explains the current response boundary.

## 4. Domain vocabulary (product concepts, not prescribed code objects)

- **Film:** A distinct cinematic work, with a stable external identity, credits and metadata; differentiate remakes and releases.
- **Film source information:** Maintained narrative/context material, principally Wikipedia, with source identity and revision. Registry owns current catalogue source context and its provenance. The former Registry film-analysis implementation is retired. The [future Film Analysis domain](film_analysis_proposal.md#purpose-and-ownership) will own separately reviewed knowledge and publication.
- **Quality:** A reusable characteristic potentially relevant to enjoyment or dislike: e.g. slow-burn storytelling, isolated environments, practical effects, demonic possession, oppressive atmosphere, folk ritual. Qualities are grouped into broad categories for classification, but need not appear as user-facing tags.
- **Expression:** A viewer's original natural-language account of what they appreciated or disliked. Expressions may correspond to several qualities and can carry context that those qualities do not capture.
- **Rating eligibility:** Ratings admits or suppresses candidates using its own state and events from Library. A dismissal remains in effect after new viewing evidence.
- **Library entry:** A viewer’s Watchlist or Watched relationship to a shared film.
- **Rating:** The viewer's overall four-level personal reaction to a watched film, carrying directional and strength information.
- **Film–quality association:** An accepted assessment that a film substantially exhibits a quality, grounded in source evidence; changes can make downstream scoring eligible for reassessment.
- **Expression–quality association:** An assessment that a viewer's expression indicates appreciation or dislike of a quality; can be re-evaluated with newer models/vocabularies.
- **Expressions profile:** An interpretation based **exclusively on the viewer's actual expressions**, retaining their context and associated qualities. Inferences from rating patterns must not be added to this profile as though explicitly stated.
- **Inferred preference profile:** The system's current positive and negative interpretation of the viewer's *entire rating history*, informed by the taste profile. It is derived, provisional and can be recalculated as explicit context evolves.
- **Recommendation / response:** A proposal to watch a film and the viewer's response to that proposal; distinct from a watched-film rating.

**People as qualities:** Do not populate an enormous static list of actors, directors, writers and other contributors. Supply film-specific candidate people dynamically from verified credits when classifying an expression. Distinguish liking a performer's involvement from liking the film's themes or story.

Categories and exact granularity are provisional. Capture distinctions that matter to matching (e.g. film set in the 1970s versus a modern film with 1970s visual style) without making every individual technique a new quality. Rich source material need not imply a hyper-specific vocabulary. Quality categories are editable data, not hard-coded dimensions.

## 5. Catalogue, sources and film qualities

### Independent film knowledge

**Recorded product commitment.** Build a human-stewarded, independently maintained factual and narrative reference for horror. Include details that help someone discover a film, decide whether to watch, remember what happened, understand how it works or reflect on a viewing. The depth of a good fan wiki is relevant when it supports those activities. Preserve deliberate ambiguity and competing readings. Human editorial review is responsible for what becomes authoritative. Automated extraction, research and verification can assist that work.

Make appropriate factual and narrative knowledge openly reusable, with provenance, attribution, source scope and applicable rights. Private personal knowledge, internal collective experiential intelligence and third-party assets subject to separate rights sit outside that commitment. Independently accepted Glutton-managed knowledge takes precedence over corresponding external inputs. Use allowed sources for unfilled coverage and prepare for external access loss. Explore rights-cleared replacements for individual artwork or media assets. Current availability can still require outside providers. These are product directions for future content, not changes to existing TMDB or Wikipedia refresh rules.

**Deferred to Phase 3.** Structured factual contributions, worklists, peer review, correction and reversal, contributor permissions, licensing and open distribution mechanisms need separate design. Bounded contributions could document a character, relationship, scene or development. AI-assisted checking can aid review, with humans accountable for accuracy. Wikimedia's stewardship offers a reference. Final governance, exports and API remain open. The [Film Analysis plan](film_analysis_proposal.md#purpose-and-ownership) owns the editorial workflow. Registry remains canonical for film identity and current attribution.

### 5.1 Initial catalogue and expansion

Target a diverse launch catalogue of about 5,000 horror films, with useful source-backed quality associations at sustainable cost. The 500-film development catalogue serves development and testing. Use TMDB’s Horror classification for the launch seed and Library discovery. Use recommendation threads and curated lists to identify films to include and check coverage across viewing experiences. Historical sourcing and selection evidence is available in the [launch manifest notes](research/horror_launch_manifest.md). Start from the provisional master vocabulary rather than generating qualities from a handful of film analyses. Initial coverage need not be exhaustive; the vocabulary and associations should be easy to improve. Include horror films with verified film-specific wins from reputable award bodies, including craft, jury and audience awards from established genre festivals. For launch, require a documented current way to watch, buy or borrow the film in at least one of the UK, Ireland, US, Canada, Australia or New Zealand, regardless of the film’s original language. Current general theatrical bookings, licensed digital access and sourceable physical editions each qualify. Record the territory and channel and verify theatrical releases separately from festival or special-event screenings. Exclude films whose only evidence is past screenings, expired offers or future release plans until a current route is documented.

Initial-release users can search TMDB from Library and request import of a missing film. Import verifies the TMDB identity and metadata and attempts to resolve Wikipedia context automatically. Verified TMDB metadata is sufficient for Library, Admin and bulk imports. Registry retains a Wikidata ID when TMDB supplies one and retains verified articles with limited context. Initial quality assignment requires usable source context. Registry enforces unique TMDB identity and Library reuses an existing canonical film. Import readiness is separate from quality assignment, which uses the chosen 60% support and category-cap baseline. Subsequent source updates use a separate workflow.

Use launch research as a discovery sample rather than a current availability list or a new taxonomy. Useful distinctions include how dread builds versus how long it lingers, physical confinement versus social entrapment, the appeal of watching together versus solving a shared puzzle, and familiarity versus an experience that is itself comforting. Keep these separate from access constraints. Sampling should include older, regional and distribution-limited titles where eligible, rather than assuming broad availability is a measure of cultural or experiential value.

### 5.1.1 Initial catalogue and media source: TMDB

**Decision, 18 October 2026:** Use TMDB for now as the initial film search and metadata provider, including credits, external identifiers, posters/backdrops and trailer references. External data and media access must be free; paid plans and licensing are outside the current budget. Media is an important part of helping viewers assess recommendations and belongs in the core discovery experience. Play trailers through their supported host embeds rather than downloading/rehosting them.

Film plot/context comes primarily from maintained Wikipedia pages; JEV assesses supplied context against defined qualities. Glutton retains its own film identities and source provenance so integrations can be changed. TMDB is selected as a practical working dependency; AI-connected use, donations and underlying media rights remain unresolved provider/licensing questions. The owner has chosen to proceed with that uncertainty; written confirmation is not an agreed prerequisite for this decision. No provider enquiry or signup has been performed in this discussion. This decision does not assert permission or create a paid commitment.

A preliminary website check found Alucarda, A Page of Madness, Tumbbad, Saloum, Skinamarink and separate 1977/2018 Suspiria records. Full seed coverage, metadata accuracy, trailer playback and UK availability still need validation. Distinguish original film year from regional release dates and re-releases. Do not treat provider overviews, trailers or artwork as automatically spoiler-safe.

Film pages should eventually provide country-specific viewing options. MVP may omit availability or use the supplied external TMDB watch-page link, with applicable attribution. Embedded offers and direct provider links remain later options; availability and affiliate relationships must remain separate from taste ranking.

TheTVDB, OMDb, Fanart.tv and KinoCheck are alternatives or supplements, not required initial integrations. Custom Glutton artwork remains an optional creative direction. The architecture brief retains research findings and the limits of the KinoCheck coverage trial.

### 5.2 Qualities and editable categories

Registry's persisted qualities, categories and initial source-backed assignment are implemented. The [Registry rules](film_quality_requirements.md#equal-starting-weights-and-personal-preference) explain the implemented support gate and category ceilings. Ratings already derives personal scores from current rating evidence. Film-source support, selection ceilings, and a viewer's positive or negative contribution serve different purposes. A film's central theme need not matter more to a particular viewer than its minimal dialogue.

Admin editing of definitions, exclusions and category settings is deferred. A future category maximum controls eligible selection proposals while a category weight would affect scoring under a separately agreed policy. Preserve equal base treatment and stable concept identity. Variable totals, common labels and correlated qualities remain evaluation questions. Current matching is specified by [Recommendations](recommendations_design.md#current-match-and-admission).

### 5.3 Sources, accepted changes and historical scores

Follow Wikipedia's maintained film pages for useful narrative/context, with retained revision, attribution and licence. BFI can supplement gaps. Plot corrections belong on Wikipedia. Registry owns accepted film knowledge. Quality maintenance uses authorised admin workflows. Start source maintenance with manual TMDB/Wikipedia refresh after seeded-content viewing and manual editing. Periodic syncing is later separately scoped work, with provider-specific cadence and retries still to be specified.

A source refresh updates source material without automatically replacing accepted qualities or rescoring users. Build manual TMDB/Wikipedia source refresh first, then wire a follow-up JEV check comparing its proposed category-limited set with current accepted qualities; show differences and require explicit application, preserving manual corrections. Separate source-sync success from failed/stale checks; unchanged results do not trigger rescoring. The scheduled quality-check policy remains open. An accepted change to a film's qualities, through initial system assignment or a deliberate admin correction, is the proposed boundary for downstream reassessment. Source refresh, candidate assessment and accepted association changes are separate actions. Initial selection and application follow the [Registry lifecycle](film_quality_requirements.md#film-quality-assessment-evidence). Manual refresh mechanics and downstream event contracts still need bounded specifications. Retrying imports or syncing sources must preserve subsequent admin quality corrections.

Preserve rating-quality and recommendation-quality records as the record of the qualities and contributions used in historical scoring. Historical explanations read those saved results. They should not reconstruct earlier recommendations from a film's current qualities or the user's current profile.

Registry retired its former FilmAnalysis and AnalysisQuality runtime. In 4B FilmQuality links an accepted set to a quality. Generated sets retain assessment provenance. Observed baselines preserve members without previous processing history. A film points to one coherent accepted quality set and retains earlier sets on replacement. The earlier decision to omit historical set identity is superseded for this work. Registry owns set membership and provenance. Ratings and Recommendations retain ownership of historical scoring explanations. [Agreed acceptance and supersession](ai_artefact_implementation_plan.md#d3--acceptance-and-supersession)

### 5.4 Film information, reporting and comparison

Present useful sourced film information, accepted qualities and their context with spoiler labelling and a way to report inaccuracies. Keep film facts/traits separate from personal predictions. Normal navigation from watched Library may warn about spoilers; direct access need not enforce watched status. Discovery cards remain spoiler-safe. First load seed data, then build admin-only viewing of canonical films, quality categories and qualities, including source context and associated-record navigation. Add manual editing afterwards, followed by manual source refresh and JEV change inspection/application. Displayed differences can be derived from retained evaluations without a separate suggestion queue. The canonical catalogue is distinct from a user's personal Library.

The proposed podcast can compare original expectations with the hosts' submitted reactions using actual historical score contributions. It does not require Glutton to own a second encyclopaedic narrative or invent predicted scene reactions. Film information, personal recommendation explanation and review comparison remain distinct presentation responsibilities, not a commitment to an analysis persistence model.

See [film-quality requirements](film_quality_requirements.md) for evidence, JEV question/request-packing discussion, reassessment boundaries and evaluation persistence.

**Exploratory film-page direction.** Before a viewing, favour spoiler-safe practical information, relevant access, intent and the viewer's own context. After a viewing, consider user-controlled access to deeper narrative and scene references, private notes, rewatch history and comparisons. Offer private factual correction routes where useful. Preserve the distinction between film facts, a viewer's experience and inferred preferences. The [current visibility rule](film_quality_requirements.md#presentation) is separate from future spoiler controls.

## 6. From expressions to recommendations

### 6.1 JEV assessment and context

JEV is the chosen engine for quality assessment and expression interpretation. Give it explicit concept definitions, exclusions and useful film/source context; preserve original viewer text. An expression can match multiple qualities and may describe a particular portrayal rather than an unrestricted liking for a topic. Presence probabilities are not preference weights.

Discuss logical judgments separately from request packing. One independent question per quality can be sent in one request, several batches or separate calls. Initial film assignment uses the chosen >=60% support baseline and category ceilings. Regular initial assignment uses one bundled support request per film, without paragraph-evidence collection. Explicit manual review may request paragraph references separately, preferably in one bundled request; multiple requests need measured cost or provider-limit justification. Expression preference-strength primitives remain separately scoped; the earlier batch-of-50 setting is not a product requirement. See [JEV questions and packing](film_quality_requirements.md#jev-questions-and-request-packing).

### 6.1.1 Experiential film knowledge and personal evidence

The [product identity](glutton-product-identity.md#film-knowledge-and-personal-preference) establishes personal observations as the primary source of user-contributed knowledge about films. Published reference material and accepted film classifications provide a starting point that works even with a single viewer. Collective learning should add knowledge of how films are experienced, including connections that conventional genre, metadata, popularity or rating correlations can miss. This knowledge should support recommendations, reference-based exploration, selected-quality discovery and other discovery mechanisms as they are developed.

Distinguish private source observations, personal preference knowledge and collective film knowledge. The same private observation may eventually inform the two derived outputs. Personal preference explains the individual's response. Film knowledge can describe an experience independently of whether a viewer liked it. For example, some viewers may find a film's long silences comforting and others may find them threatening. Both accounts can help explain how the silence works without turning either reaction into a verdict about the film.

Judge patterns by independent support, volume, consistency and the known limits of the sample. Preserve meaningful contradictory accounts, distinguish qualities of the film from viewers' reactions, and account for uncertainty and sampling bias. Recurring reports can point to a quality, a distinctive manifestation, a relationship between qualities or a useful connection across films. Frequency alone cannot establish the quality or the cause of a reaction.

Written observations are foundational. Explicit choices, comparisons, explanations and associations from useful personal activities could provide additional evidence. Interpret each signal in the context of the task and the viewer's reason for making it.

| Evidence | What it can tell us |
| --- | --- |
| Explicit film rating | The viewer's stated response to a film overall. |
| Personal film observation | What the viewer noticed or experienced and how they describe it in their own words. |
| Comparative preference signal | Which film the viewer preferred in a particular choice. |
| Contextual preference | What the viewer valued under particular conditions, such as a mood, theme or combination of qualities. |
| Experiential observation about a film | How an experience or quality manifested in that film. |
| Observation about a relationship between films | A shared experience, a meaningful difference or a reason two otherwise dissimilar films fit together. |

A choice between films leaves existing ratings intact. The viewer may like both films. One comparison alone supplies limited evidence for adding or removing an accepted film quality. Preserve variation, conflicting observations and uncertainty in any collective interpretation. Private observations created through activities have the same access boundaries and disclosure requirements as private film notes.

Current processing uses observations for personal discovery. Before introducing collective analysis, decide which previously collected notes, if any, are eligible and how changes, deletion and any withdrawal apply to source notes and derived knowledge. Review the Terms, Privacy Notice, in-product explanation and data-processing arrangements, including authorised access, retention and any provider use. Collective outputs must protect private notes, identities and identifiable preferences. Users choose whether to share their original text explicitly. Processing design, schedules, confidence models, storage and ownership of any new workflow remain open. [Product direction for collective evidence](glutton-product-identity.md#film-knowledge-and-personal-preference)

### 6.2 Preference evidence and contextual reinterpretation — core MVP behaviour

Glutton uses **one recommendation process with two complementary sources of evidence**:

1. **Rating-pattern evidence:** Each of the four ratings contributes positive or negative evidence for the qualities associated with the rated film. Brilliant/Garbage contribute more strongly than Pretty Good/Not For Me. A quality recurring across positively rated films accumulates positive evidence; recurring across negatively rated films accumulates negative evidence. Do not infer positive appreciation from mere exposure or frequency of watched films. Rating-only users must still receive useful recommendations.
2. **Explicit-expression evidence:** The user's actual words, classified against qualities with relevant sourced film context, identify more particular reasons for enjoyment or dislike. An expression may concern *how* a quality is presented, not simply the presence of a topic (e.g. liking **monstrous, non-romanticised vampires** does not establish an unrestricted liking for vampires). Preserve original wording and contextual meaning. Support matching multiple qualities without prematurely requiring compound or conditional-quality infrastructure.

The **taste profile is derived only from explicit expressions**, never from rating patterns or earlier inferred preference scores. It can become more precise as users express more. The **inferred preference profile** aggregates rating evidence and may use that taste profile as an interpretive lens to attribute greater relevance to some of the qualities present in previously rated films. For example, an explicit appreciation of grotesque practical effects may make those qualities more plausible explanations for older positive ratings that had no expressions. New expressions should not be retroactively fabricated for those ratings.

**Contextual reinterpretation of historical ratings is an MVP requirement.** The product must be capable of updating its inferred view of *all* rated films in light of a meaningfully changed taste profile; it is not enough merely to append new expression weights to future recommendations. This compounding behaviour is central to Glutton's engagement promise.

Maintain the distinction between direct evidence and inferred attribution. Reinterpretation must not recursively feed its conclusions into the taste profile or count reinterpreted evidence as independent additional user statements. The initial numeric formula, balance between implicit and explicit evidence, degree of redistribution and approach to conflicting/conditional preferences are **open experimental and architectural decisions**.

### 6.3 Save-time assessment, profile building and reassessment

Saving a rating durably schedules a rating quality assessment. A journal change also requests a Glutton Profile assessment. Viewers can continue rating while either workflow runs.

The rating quality assessment checks the film’s journal and applies the published Glutton Profile to unresolved qualities. The overall rating supplies the baseline. The Glutton Profile assessment looks for preferences across the viewer’s original journals, and publishing a new revision requests reassessment of current rating quality scores. This lets a viewer who adds journals after rating many films benefit from profile evidence on those earlier ratings.

Reassessment supersedes the previous score set and retains the evidence and policies that produced it. Recommendations reflect the latest applied rating quality scores. Inferred scores stay outside profile synthesis. See the [Ratings scoring design](ratings_scoring_design.md) and [assessment rerun guide](assessment_reruns.md) for current triggers, evidence reuse and recovery.

### 6.4 Matching baseline

Recommendations use positive and negative applied evidence, including ratings without notes. The film page and recommendation card share the same current match. A match describes how a film's assigned qualities fit the viewer's evidence from other films. It should never stand in for certainty about enjoyment. The [Recommendations contract](recommendations_design.md#current-match-and-admission) owns the minimum evidence, queue, formula and response rules.

The Ratings onboarding picker and **Surprise me** provide alternatives for viewers without rating candidates. Selections the viewer confirms enter the normal rating queue. Browsing films, submitting a rating, rejecting a suggestion and adding a film to the Library retain separate meanings.

Test whether sparse or correlated qualities obscure relevant candidates and compare rating-only results with results informed by original journals and later profile revisions. Contextual and conditional discovery remain opportunities. [Coverage and future explanations](recommendations_design.md#coverage-and-future-explanations)

### 6.5 Evaluation

Test coverage (important characteristics captured), overlap (meaningful similarities across films), discrimination (different films remain distinguishable) and usefulness to users. Evaluate the agreed JEV question design on expressions that are short, elaborate, ambiguous, multi-quality and paraphrased, including cases with no appropriate quality. Measure precision/recall against hand-labelled examples, cost and latency. Measure recommendation usefulness separately from quality-tag overlap. Compare **rating-only** recommendations against **expression-informed, historically reinterpreted** recommendations. Test positive and negative recurring signals; an isolated liked film with an otherwise unfamiliar quality; expressions that identify a particular portrayal rather than a whole genre; changes that materially affect and do not affect the taste profile; and before/after recommendation rankings on a refresh. Verify that repeated recalculation without new inputs does not amplify preference strength. Re-evaluate previously stored data after vocabulary or prompt changes where justified.

## 7. MVP scope and staged delivery

**Foundational MVP / first working loop**

- Bulk seed and user-requested TMDB missing-film imports with automated Wikipedia enrichment and quality assignment for films with usable context. Library can add verified TMDB films while Wikipedia context is unavailable.
- Catalogue/admin delivery order: load the seed; view canonical films/categories/qualities; add manual editing; add manual TMDB/Wikipedia refresh; then wire JEV change checking with explicit application. No persistent suggestion queue is required initially.
- A cycling rating interface with dismissal, direct Watchlist addition, four levels of personal enjoyment and one optional field for film notes.
- A Library with Watchlist and Watched, pending-rating access and the ability to revisit ratings and notes.
- Provide source-backed film information and accepted Registry qualities with appropriate spoiler guidance and a route to report inaccuracies. These capabilities replaced the retired Registry analysis workflow. The independent [Film Analysis domain](film_analysis_proposal.md) remains planned work outside the foundational loop.
- **Implemented Ratings scoring.** Assess the saved rating using direct journal evidence first, the latest published Glutton Profile available when assessment starts for unresolved qualities, and the overall rating as a fallback. Profile synthesis uses original journal notes and excludes rating values and inferred scores. [Ratings scoring and profile synthesis](ratings_scoring_design.md#rating-quality-assessment)
- Positive and negative preference inference from recurring qualities across rated films, including for users who never submit expressions.
- **Implemented contextual reinterpretation.** Journal changes record pending profile work. Production periodically dispatches pending refreshes, with an authorised self-refresh path. Profile publication queues reassessment of current ratings. [Refresh and reassessment](assessment_reruns.md#rating-edits-and-glutton-profile-refreshes)
- **Implemented Recommendations.** Match uses current applied Ratings scores. The individual card supports Accept, Reject and a Library-owned Mark Watched shortcut. The Glutton Profile presents personal quality signals. Evaluating alternative preference signals and richer explanation or discovery remains separate work. [Current match and admission](recommendations_design.md#current-match-and-admission) · [Evaluation and exploration](recommendations_design.md#coverage-and-future-explanations)
- A usable bulk-rating flow that does not require selecting tags.

**Subsequent milestones**

- Admin source and vocabulary maintenance follow the seed, view, edit, refresh and check path. The collective knowledge objective is agreed. Its implementation and privacy requirements are separate from catalogue maintenance.
- A separate conversational reflection or rewatch experience is an optional future experiment, not a committed milestone.
- More expressive recommendations and richer feedback, including optional rejection reasons, where evidence justifies it.

**Explicitly out of scope initially**

- Public editing of film analyses and member reputation systems.
- Separate objective film-quality ratings.
- Forced positive-and-negative characteristic capture for every film.
- Broad film coverage beyond horror. Internal social features are outside the product direction.
- Exhaustive fine-grained quality hierarchies, elaborate conditional-quality modelling, and constant live generative processing. (Basic retrospective reinterpretation **is** in scope.)
- Subscriptions, mandatory paid tiers, advertisements, paid ranking or acquisition-driven growth features.

### 7.1 Available and retained capabilities

Users can privately rate films and write observations, browse Watchlist and Watched, get personalised recommendations and, as registered users, view their Glutton Profile when it is ready. Guests can use the core discovery loop and confirm an account to keep their activity. The [implementation plan](implementation_plan.md#current-progress) tracks delivery details and availability.

Community Curations, Film Debriefs, member profiles, discussion, endorsements and in-app moderation are retained in code and disabled. The former collaborative-discovery roadmap is superseded. The [retained Community architecture](community_niche_requests_architecture.md) preserves the prior decisions.

### Phase 2 foundations

The previously agreed foundations concerned Home and private activity, focused Ratings and Discovery, contextual profile feedback, film reference pages, action history, and public communication. The [current progress](implementation_plan.md#current-progress) and [implemented routes](../config/routes.rb) distinguish what is available today. Preserving this direction carries no new delivery order.

- **Implemented.** Home previews personal activity and relevant next work. Ratings offers individual cards, a separate history and onboarding selection. The rating flow acknowledges the save independently from pending or completed scoring and profile updates. Profile distinguishes a published summary from insufficient journal evidence. The [Ratings feedback contract](ratings_scoring_design.md#score-changes-shown-to-viewers) covers current-flow and historical results. The installable web app is an online presentation of the same Rails workflows.
- **Committed direction, unimplemented details.** Discovery should support a highest-match list and selection of multiple candidates for focused, individual consideration while keeping direct entry to the card. Selecting candidates for consideration changes neither Library nor recommendation responses. Preserve list/filter/selection context across focused work where useful. Keep skipped and rejected histories distinct, by most recent relevant action, with intentional reconsideration. The exact meaning of Skip, undo/back, reversal and subsequent eligibility remains open. An item the viewer rejected must not silently return to the active population. The implemented path serves an individual card and offers acceptance/rejection.
- **Exploratory.** Let Home convey useful recent progress and preview domain-owned activities with clear links. Consider non-identifying aggregate participation and catalogue coverage only where reliable and privacy-preserving. A viewer should be able to understand their personal activity without a checklist, public rankings or obligations. Explore deeper candidate and profile context as the individual experience warrants it.

### Public roadmap and private feedback

**Committed direction, delivery priority open.** Provide a public roadmap discoverable to signed-out visitors, guests and registered viewers. Separate currently available capabilities, agreed work in development and exploratory plans. Explain purpose and personal value, update status as decisions change and avoid unsupported delivery dates. The current public contact channel at `hello@glutton.watch` supports private feedback. A roadmap should invite direct feedback on committed work, exploration and unmet needs without requiring public voting, comments, a feedback system or membership. Placement and presentation remain design questions.

### 7.2 Areas for product discovery

Preference intelligence, experiential discovery and personal expression are complementary areas of product development. Their examples below are hypotheses for discovery. Start by studying what horror fans already do and what they already create or share. Scope, priorities, delivery timing and designs remain open.

#### Discovery priorities and decision criteria

Viewing selection, Head-to-Head, connection and distinction challenges, quality-based library exploration and double bills were preferred early areas of discovery once foundations could support them. They remain candidates without a delivery order. Evaluate whether a viewer acts on an insight, recalls a viewing, makes a better viewing choice or gains an artefact useful to its recipient. Assess reference accuracy and decreasing dependency on external information where relevant. Recognition and voluntary return can be useful evidence. Time spent, posting frequency and sharing rates alone do not establish value.

Explore optional reasons for a Recommendations rejection, attached only to the viewer's own response. A viewer can proceed without answering. Keep that feedback out of automatic Glutton Profile updates and distinct from post-viewing ratings, film journals and generic product feedback. Format, timing, visibility, retention and how to use the feedback remain open. A later deterministic, spoiler-safe match explanation has a separate [evidence contract](recommendations_design.md#coverage-and-future-explanations).

#### Preference intelligence

Explore what a viewer can learn from their ratings alone. Candidate insights include preferences for individual qualities, recurring combinations, conditional preferences, exceptions, differences between positively and negatively rated films, previously unrecognised preferences and changes over time. Use examples from the viewer's own rated films to make an insight inspectable. Distinguish patterns observed in ratings from what the viewer explicitly said in notes. Check sample size, correlated qualities and the reliability of each pattern. Associations alone cannot establish what caused a film to work for someone.

Explore both a viewer choosing what to investigate and the system suggesting an insight or activity. Keep the opportunity useful to a viewer who has never journalled. Preference-oriented activities could start on Profile without implying a separate Games destination.

#### Experiential discovery

Explore letting viewers select qualities from one film, find qualities shared across several films, or build their own combination. Include or exclude particular qualities, start from a preference pattern, explore the Watchlist or Watched library by experiential criteria, or deliberately look beyond an established profile.

For example, a viewer could choose two or three qualities that capture what they want to experience again from a film they enjoyed. A search for slow-building dread and an isolated setting could return very different films from a search for practical effects and body transformation using the same reference. The viewer's selected qualities define the similarity that matters for that search.

#### Personal expression

Explore tools that help people articulate their horror knowledge, tastes and experiences. Build on the viewer's library, ratings, observations and Glutton Profile, as well as Glutton's shared experiential film knowledge. Private reflection can have value on its own. Tools can also help viewers make recommendations, write reviews or observations, build themed collections or rankings, compare films, run viewing challenges, revisit a period of viewing, articulate their horror tastes, or make articles, podcasts and videos. Games and other recreational activities are another way to reflect and express taste.

#### Personal library exploration and curation

Explore combining experiential qualities with existing library criteria, such as Watchlist or Watched and personal ratings. A viewer could use these filters to find a Watchlist film for a mood, identify watched films with selected qualities, explore patterns across positive or negative ratings, or assemble a collection around an experience.

For example, someone answering a recommendation request on Reddit could pick two or three qualities that fit the request, limit results to films they rated positively, refine the result and export a selection to share there. The same workflow could help them make a private collection for their own use.

Consider dynamic curations based on saved criteria, fixed curations of deliberately selected films, and generated sets that the viewer can refine. Each serves a different need. How a collection is created, updated and preserved remains open.

#### Watchlist, ownership and viewing selection

**Exploratory.** Watchlist building can be a meaningful activity without an immediate decision to watch. Let a person remember why a film belongs there and express occasions, mood associations, tags, rewatch intentions and practical constraints. These dimensions can overlap. Owning a physical copy and knowing its format or edition differs from owning digital access through a platform, having temporary streaming or rental availability, and being able to watch it today. Ownership, viewing occasions, overall ratings and membership of a curated collection are separate concepts.

Choosing what to watch can start from a known set of options. Explore shortlists that can be saved and refined, filtering by runtime, ownership or availability, qualities, tags, mood, prior viewing and intent. Progressive elimination lets the viewer consider different perspectives and narrow a set while retaining the choice. For external sharing, explore a self-contained shortlist or request that states the occasion and why films fit. A reusable living collection and a time-bound request have different lifecycles. Optional post-watch reflection can close the loop without requiring someone to report back publicly. Acquisition and expiry of external access data, tags, shortlist lifetime and the boundaries of a viewing occasion remain open.

#### Selective sharing

Explore experiential film lists, personal recommendations, selected observations, Glutton Profiles, preference insights, film comparisons, personal rankings, viewing retrospectives, challenge results, Head-to-Head and tournament results, and resources for horror creators. Start with what the recipient needs in the destination where it will be used. Candidate formats include branded images, formatted text, structured exports and read-only links. Use a self-contained format where appropriate so people can access the content directly.

Keep personal information private by default and let viewers choose exactly what to include. For a hosted representation, evaluate visibility, persistence and revocation. Clear attribution should help interested recipients find Glutton while preserving the artefact's usefulness. Personal value comes from what the artefact helps the viewer do, including when they keep it private.

Start with portable images or text and destination-native discussion or polls where allowed. Give recipients an independent reason to interact with the film selection or question. A passive Profile image has less initial value unless it supports a clear purpose. Explore bounded interactive links or a platform integration only after demand and community acceptance. Exclusive publishing, required links and intrusive attribution would undermine the intended value in the recipient's own space.

#### Experiential games

Explore activities that provide entertainment and reflection in their own right. They may also help viewers articulate preferences, produce shareable results and provide evidence about films. Play, participation and sharing should remain voluntary. Public leaderboards, engagement targets and hosted social features are outside this scope.

##### Head-to-Head

As an exploratory example, show two films a viewer has watched and let them choose between them. They can optionally explain their choice. A session of comparisons could produce a record of selections to keep or share. Choosing can be enjoyable in itself, reveal a preference the viewer had never articulated and surface comparative evidence that separate ratings can miss.

For example, a viewer comparing *Alien* and *The Thing* might describe how confinement builds tension in both films and explain that interpersonal distrust makes *The Thing* more compelling to them. The explanation could tell Glutton something about that viewer's relative preference among sources of tension, qualities of both films, and the relationship between a shared experience and each film's distinctive approach. The choice leaves each film’s existing personal rating intact and does not by itself show dislike of the other film. Compare overall preference or an explicit experiential dimension.

Pairings should be interesting and relevant to the viewer. Explore films with similar qualities and different personal ratings, similar ratings and different qualities, the same quality expressed in different ways, or contrasting experiences. Also consider films for which more experiential evidence would be useful and pairs chosen directly by the viewer. The value of a pairing to the participant takes precedence. Pairing criteria, session structure and game mechanics remain open.

##### Other concepts

- **Horror Tournament.** Progress through a bracket of watched films to find personal favourites, including within a defined category.
- **What Connects Them?** Identify experiential links between films that genres or existing labels can miss.
- **The Odd One Out.** Invite viewers to explain what distinguishes one film from the others. Several interpretations can be valid when they emphasise different qualities or experiences. The activity has no predetermined correct answer.
- **Perfect Double Bill.** Pair films with complementary experiences.
- **Pick Your Qualities.** Choose between different horror experiences.
- **Build Your Top Five.** Make a personal selection around a theme or experience.

### 7.3 Evaluating prospective capabilities

Use the following criteria in discovery and prioritisation. The [growth strategy](glutton-product-identity.md#product-led-growth-through-personal-expression) explains why useful external expression matters.

- Independent personal utility.
- Enjoyment or expressive value.
- Fit with activities horror fans already undertake.
- Potential to produce useful and interesting shareable artefacts.
- Potential to introduce relevant new viewers to Glutton organically.
- Contribution to personal preference knowledge.
- Contribution to collective experiential film knowledge.
- Development and operational complexity.
- Potential to enable additional capabilities.

When ideas provide comparable personal value, favour those that help people express themselves externally and can introduce others to Glutton. Prioritise foundations that can enable multiple forms of personal utility and shareable output when there is evidence for those uses. Evaluate reuse against concrete needs before building abstractions. Shareability is optional for any individual feature. Essential quality, reliability and core discovery work retain priority on their own merits. These criteria guide choices as evidence emerges. The examples in this brief carry no delivery order.

## 8. Working vocabulary and design limits

The [historical vocabulary](film_qualities/vocabulary.json) is provisional editorial material, not accepted production assignments or validated preference prediction. Retained [matching inputs and six review examples](film_qualities/README.md) support initial assignment policy and admin improvement design; the old community-publishing proposal has been superseded. Further individual-quality tuning is not a prerequisite. Superseded generative-analysis and JEV tuning artifacts were removed at the owner's request; [concise findings](ai_and_film_analysis_references.md#private-documentation-archive) preserve the useful evidence and limitations.

Editable categories and initial film-quality assignment are implemented. FilmQualityAssessment records selection decisions and links to the independent FilmQualityJudgment for new successful inference. FilmQualitySet owns the accepted membership and later reassessment remains to build. Historical score contributions must remain inspectable as vocabulary and film assignments evolve.

## 9. Sustainability, monetisation and long-term possibilities

**Growth strategy:** Product-led growth through personal expression is the primary marketing and acquisition strategy. Useful product capabilities give people a reason of their own to create an artefact and optionally use it elsewhere. Useful artefacts can introduce people who will benefit personally, while ordinary use can strengthen collective film knowledge. Creator outreach, Reciprocal Referrals and editorial initiatives support this approach. [Strategy and evaluation](glutton-product-identity.md#product-led-growth-through-personal-expression)

**Operating goal:** Glutton can succeed as a small personal project that real horror enthusiasts use and return to. Revenue is welcome insofar as it offsets infrastructure, metadata, hosting and AI costs as usage grows; profitability, recurring revenue and business scale are **not** success conditions. Keep costs observable and predictable, particularly for source assessment, quality scoring, profile synthesis and periodic reassessment; future conversations would add another variable cost. Reuse sourced context and classifications wherever practical, set sensible limits on variable-cost operations, and revisit those limits using actual usage data.

**Initial monetisation stance:** No subscription requirement and no paywall in the MVP. Basic rating, free-text expressions, core recommendations and accessible film analyses should remain free. Consider an unobtrusive mechanism for **voluntary one-off donations** once there are users; it should not interrupt the product experience. If the future interactive/ThoughtForm-like reflection experience has substantial marginal AI costs, optional pay-per-use or one-off credits could be explored later, rather than assuming a subscription. Do not paywall it until usefulness, demand and cost are understood.

**Where to watch:** A useful product feature irrespective of revenue. Let viewers see legitimate streaming, rental or purchase options for recommended films, ideally country-specific, with clear provider attribution. The availability-data integration and any affiliate-tracking mechanism should remain conceptually separate from recommendation selection and ranking. Investigate whether reliable UK streaming availability, title-level links and affiliate payments can realistically be obtained; these are **unverified commercial/integration dependencies**, not assumed capabilities. A low-friction prototype might use TMDB's watch-provider information, while direct JustWatch/other partnerships are potential later options subject to terms and eligibility. Optional physical-media affiliate links may suit enthusiasts. Clearly disclose affiliate relationships.

**Licensing and contributor rights:** Public accessibility does not automatically mean source material, imagery, metadata or reviews can be republished or commercially reused. Check provider terms, attribution and permitted use before enabling donations/affiliates or scaling. Before implementing collective analysis of private observations, settle evidence, access and data handling. The v2 disclosure describes possible future processing. The actual workflow, treatment of previously collected observations and required disclosures and arrangements need review before it begins.

**Long-term opportunity, not roadmap obligation:** A distinctive recommendation experience, useful source-backed film qualities, an evolving quality vocabulary, and personal discovery tools may become independently valuable. A discovery platform might someday wish to partner with or acquire Glutton. That is an optional outcome of building something people value, **not** a reason to adopt startup-style growth targets, premature commercial architecture or engagement tricks. The product remains successful if it stays small, loved and economically sustainable.

## 11. Open product questions / acceptance tests

**Open:** Where-to-watch data availability, provider licensing and actual affiliate eligibility; when to expose a voluntary donation link; how AI usage costs change with real users; how to display rating strength without implying artistic merit; spoiler labelling and presentation details; source coverage sufficient for useful initial qualities; JEV request packing; exact Jev primitives and thresholds; the initial evidence weighting and contextual attribution strategy; criteria for meaningful taste-profile changes; taste-profile structure and validation of the JEV novelty/change gate; library transitions and re-rating/expression edit and deletion behaviour; how detailed recommendation explanations should be.

**First-success tests:**

1. Can someone rate a dozen familiar films quickly, **without writing any expressions**, and still receive plausible recommendations?
2. Can it accumulate distinct positive and negative evidence from qualities repeatedly appearing in films the viewer rates? Can it identify meaningful shared qualities from the expressions users do choose to write?
3. Can it suggest an unclassified film, surface the viewer’s strongest quality signals on their Glutton Profile, and exclude a film after acceptance, rejection or marking it watched without adding false enjoyment evidence?
4. Can users inspect sourced film information and quality context, and report an inaccurate association?
5. Can classifications be regenerated after a quality change without losing the viewer's original expressions?
6. After a viewer supplies an informative expression, can Glutton **reinterpret older ratings** and produce sensibly changed recommendations at a periodic refresh (or optional on-demand refresh), without manufacturing new explicit expressions or self-reinforcing scores?
7. Can deferred JEV scoring preserve direct expression evidence separately from profile-informed interpretation, with new explicit evidence taking effect after processing and historical interpretations improving after refresh?
8. Can viewers manage Watchlist and Watched, find watched films awaiting ratings, revise ratings/expressions, and reconsider dismissals?
9. Can viewers dismiss a Ratings prompt or add the film to their Watchlist? Does marking it watched make a film without a rating available to rate while preserving any explicit dismissal?
10. Can source information be refreshed independently of accepted quality changes, with scoring updated only for relevant accepted changes?

**Engagement validation:** Use early-user conversations and observed return behaviour to test whether post-film journaling becomes a habit. These are learning questions, not evidence that the habit has already formed or a requirement to implement new tracking:

1. After the next horror film they watched, did the viewer think of Glutton and return to write notes without a personal prompt from the owner? Include films found outside Glutton and look for repetition across successive watches.
2. Did writing help them understand or preserve their reaction before any assessment or profile update completed? What made the visit worthwhile, or prevented them from writing?
3. Do viewers revisit earlier notes to remember a film or reflect after a rewatch? Does the developing journal, profile or discovery experience give them a reason to keep contributing meaningful notes?

Do not equate note length, daily visits or recommendation acceptance with this engagement goal. Assess meaningful notes through the personal experience they capture; assess recommendation usefulness separately through subsequent viewing and reactions.

**Product hypothesis:** A rewarding film journal can become part of a horror enthusiast's post-film ritual. Ratings identify recurring patterns in what they like and dislike; optional expressions preserve the experience and provide context to reinterpret those ratings more intelligently. Reflection gives each visit immediate value, while a growing journal and increasingly relevant profiles and recommendations give it compounding value. Validate the journaling habit and discovery benefit separately. **Discover more of what you love about horror.**

## Ratings workflow clarification — 21 October 2026

Ratings serves eligible candidates oldest first by creation time and ID. Catalogue replenishment fills only the requested shortfall. Watched events can admit films without a rating into the same queue. Each RatingFilm records dismissal and suppression independently.

## Policy and permission requirements

Keep Terms of Service and Privacy Notice accessible at stable URLs. Registration records the accepted Terms version and time and the Privacy Notice version presented. A policy change before submission requires fresh review. Preserve prior policy receipts. Any collective use of private observations still needs agreed handling and disclosure.

## Current navigation

Home, Ratings, Recommendations and Library are primary destinations. Registered viewers also have Glutton Profile and account settings. The initial default is Ratings until five distinct films are rated, then Home. An explicit authorised destination takes precedence. Anonymous previews use illustrative activity and a guest session starts through explicit entry. Mobile navigation uses a destination selector below the wordmark. Library preserves the active collection, query and rating filters in the URL. Film pages and Library link to the [Ratings-owned entry points](ratings_targeted_entry.md).
