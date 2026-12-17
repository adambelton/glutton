# Glutton

Glutton helps horror viewers understand what they enjoy and find films through the qualities and experiences they value. Ratings, notes, Glutton Profiles and library activity are private. Anonymous previews are read-only. Viewers can start a guest session, then keep that activity by confirming an account or discard it under the guest closure rules.

The app uses Rails, PostgreSQL, Phlex, Tailwind, Hotwire and GoodJob.

## Project guides

- [Product identity](docs/glutton-product-identity.md) and [product requirements](docs/product_brief.md)
- [Application architecture](docs/architecture_brief.md) and [domain event contracts](docs/domain_events.md) · [Recommendations](docs/recommendations_design.md)
- [Development and verification](docs/development.md) and [agent instructions](AGENTS.md)
- [Operational resources](docs/operations/third_party_services.md) and [AI maintainer reference](docs/ai_maintainer_reference.md)
- [Implementation plan](docs/implementation_plan.md) and [historical archive reference](docs/ai_and_film_analysis_references.md#private-documentation-archive)

To run locally with PostgreSQL available, use `bin/setup --skip-server` and then `bin/dev`. Run `bin/ci` for the repository checks.

## Copyright

Copyright © 2026 Adam Belton. All rights reserved.

Glutton's source code is publicly accessible for transparency and educational reference. No open-source licence is granted. Except as permitted by applicable law or GitHub's Terms of Service, reproduction, redistribution, modification or commercial use requires prior written permission.

Third-party components and content remain subject to their respective licences and terms.
