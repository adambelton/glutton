# Glutton

Glutton is a personal horror discovery platform. It helps viewers understand what they enjoy about horror and find films through the qualities and experiences they value. Personal ratings, notes, profiles and library activity are private. The product direction also supports personal expression, including artefacts viewers could use outside Glutton. Social interaction takes place outside the platform. The [product direction](docs/glutton-product-identity.md#film-knowledge-and-personal-preference) also uses private observations as the basis for learning about films and their experiential connections. The current application uses observations for personal discovery. Collective analysis is a future capability.

Useful personal artefacts that viewers choose to share outside Glutton are the basis of its [product-led growth strategy](docs/glutton-product-identity.md#product-led-growth-through-personal-expression).

## How it works

1. **Home** shows rating and recommendation candidates, Library stats and recent Library activity. Viewers start in Ratings until they have rated five distinct films, then default to Home. They can open Home from navigation at any time after entry.
2. **Ratings** presents one film at a time. Viewers can save a rating and optional film notes, skip the film, or add it to their Watchlist. The sidebar shows recent activity and opens **Rating History**, where viewers can update ratings and reopen dismissed films. Existing eligible candidates are served oldest first. When Ratings needs a new candidate, TMDB vote count helps it choose films viewers may recognise.
3. **Recommendations** unlocks after five distinct films have current ratings with applied quality scores. It ranks eligible films using the signed contributions of their qualities across the viewer’s current applied rating scores. The selected film stays visible while it remains eligible and unanswered. Accepting it adds it to the Watchlist through Library. Viewers can also reject it or mark it watched. The card shows a trailer when Registry has one.
4. **Library** has Watchlist and Watched poster grids. Viewers can combine rating filters on Watched and open a film to add or revise its rating. Marking a film watched can make it available for rating.

Registered viewers can open **Glutton Profile** from navigation to see their private taste profile and quality rankings. Anonymous visitors can try a read-only preview or explicitly start a guest session. Guests can keep their activity by confirming a registered account.

Film titles link to the canonical film page, which shows film details and the viewer’s match score, rating and available actions.

## Terms used in the project

| Term | Meaning |
| --- | --- |
| **Film** | Registry’s shared record for a specific film, with TMDB metadata and Wikipedia context where available. |
| **Quality** | A characteristic such as slow-burn storytelling or practical effects. Registry records which films exhibit each quality. |
| **Rating** | A viewer’s overall reaction to a film. The four choices are Brilliant, Pretty Good, Not For Me and Garbage. |
| **Film notes / expression** | Film notes are the viewer’s own words about what they liked or disliked. The scoring and profile code uses *expression* for that evidence. |
| **Taste profile** | An interpretation of what the viewer explicitly expressed in their film notes. Ratings can use the profile to interpret other ratings. |
| **Applied quality scores** | The current per-quality contributions for a rating. They can come from direct evidence in notes, profile-informed interpretation, or the baseline rating. A newer profile can trigger reassessment of older ratings. |
| **Dismissal, rejection and suppression** | Dismissal closes a Ratings prompt. Rejection answers a recommendation. Suppression affects eligibility after activity elsewhere, such as adding a film to the Watchlist. |

## System boundaries

Glutton is a Ruby on Rails application with PostgreSQL, server-rendered Phlex views, Tailwind and Hotwire. English application copy lives in Rails locale files.

- **Identity** owns guests, accounts, registration, sessions, conduct receipts, account closure and replay.
- **Registry** owns canonical films, source metadata and film qualities. Catalogue inspection is available to superusers.
- **Ratings** owns its candidate queue, rating revisions, assessments and taste profiles.
- **Recommendations** owns ranking, selected films and their responses.
- **Library** owns each viewer’s Watchlist and Watched entries.
- **Community**, retained and disabled, owns the former public profiles, posts, discussions, endorsements and moderation records.
- **Foundation** owns event transport, stream coordination, delivery receipts and recovery.

Domains can read authoritative data across these boundaries while preserving viewer access. Orchestration wires permitted reads, and the owning domain handles writes. Durable events coordinate follow-up work, such as turning an accepted recommendation into a Watchlist entry. See the [domain boundaries index](docs/domain_boundaries.md).

## Project guides

- [Product direction](docs/glutton-product-identity.md) for governing principles and positioning.
- [Product brief](docs/product_brief.md) for the intended viewer experience and exploratory capabilities.
- [Phase 2 product brief](docs/glutton-phase-2-product-brief.md) for Home, Ratings, Rating History and the other personal pages.
- [Implementation plan](docs/implementation_plan.md) for current progress and release work.
- [Ratings scoring design](docs/ratings_scoring_design.md) for evidence, scoring and reassessment.
- [Development guide](docs/development.md) for setup, configuration and operator commands.

To run locally with PostgreSQL available, use `bin/setup --skip-server` and then `bin/dev`. Run `bin/ci` for the repository checks. See [AGENTS.md](AGENTS.md) before making changes.

## Copyright

Copyright © 2026 Adam Belton. All rights reserved.

Glutton's source code is publicly accessible for transparency and educational reference. No open-source licence is granted. Except as permitted by applicable law or GitHub's Terms of Service, reproduction, redistribution, modification or commercial use requires prior written permission.

Third-party components and content remain subject to their respective licences and terms.
