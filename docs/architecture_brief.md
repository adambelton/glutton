# Application architecture

Glutton is a server-rendered Rails application with PostgreSQL, Hotwire and GoodJob. Deploy web and worker processes from the same application. Domain boundaries express ownership and lifecycle. Shared PostgreSQL reads and a common deployment keep coordination simple while the product has no demonstrated need for independent services.

## Domain responsibilities

| Domain | Owns |
| --- | --- |
| Registry | Canonical identity, metadata, media, source provenance, vocabulary, film quality judgments, assessments and accepted sets. Current reads use the film’s explicit pointer. [Registry rules](film_quality_requirements.md) |
| Library | The viewer's canonical Watchlist or Watched relationship. Derive rating display from Ratings. |
| Ratings | Rating admissions, submissions and revisions, private notes, applied quality scores, Glutton Profile and reassessment. [Scoring](ratings_scoring_design.md) · [Ratings browser contract](ratings_targeted_entry.md) |
| Recommendations | [Match, eligibility, ranking, queue, responses and evidence](recommendations_design.md). Acceptance publishes a fact that Library can act on. |
| Identity | Account and session state, guest registration, credentials, access, closure and restore replay. |
| Community | Retained and disabled. Owns member participation, posts, discussions and moderation. [Retained lifecycle](community_niche_requests_architecture.md) |
| Foundation | Shared event delivery and recovery, technical AI execution and diagnostics. Domain owners retain evidence, proposals and acceptance. |
| Film Analysis (planned) | Editorial evidence, analytical steps, accepted knowledge and publication, on Registry film identity. [Active plan](film_analysis_proposal.md) |

## Core concepts and invariants

Current Registry qualities, the viewer's original notes, accepted preference scores and a recommendation response are different facts. Watched does not imply rated. “Haven't seen it” suppresses Ratings prompts without creating a Library classification. Complete ratings supply viewing evidence to Library through the [event contract](domain_events.md). Never inflate a preference by repeatedly applying the same evidence. Retain enough provenance for earlier accepted scores and explanations to remain interpretable when source evidence or policy changes.

Rails controllers validate HTTP shape and organise responses. Application services load entities, establish freshness and coordinate rules, locks and transactions. Models own domain actions and permission rules. A transition service between model types can coordinate the source and destination. The source declares the actions it supports. Trust declared collaborator roles at internal boundaries and validate uncertainty where it enters. The [engineering requirements](../AGENTS.md#object-roles-and-behaviour) apply to code and tests.

For guest registration, GET resolves confirmation access without attachment. The completion coordinator locks the source user before the pending registration and revalidates the token. Identity models preserve short stored STI labels, and session resumption checks current ownership and activity. A cookie expiry conveys the session's browser duration. It does not impose a registered server-side TTL.

Identity verifies credentials and issues sessions under the same account lock used by password recovery. Keep that boundary across credential changes and session invalidation. Identity owns stored conduct receipts, account closure and restore replay. Retained Community owns its participation decisions under current access rules.

### Service organisation and naming

Application services live in `app/services/<owning_domain>/<capability>` where a meaningful capability exists. A capability names a stable responsibility or outcome: Ratings uses CandidateSelection, RatingRecording, QualityScoring and TasteProfiling; Library uses CollectionManagement. Registry separates CatalogueMaintenance, QualityManagement and CatalogueQueries. CatalogueQueries is a read grouping for administrative inspection, previews and ordered IDs; it does not imply UI-only browsing. Identity uses AccountAdministration, Authentication, Registration and PasswordRecovery, with shared MailOrigin and ReturnDestination at its root. Recommendations uses CandidateSelection for ranking and next-film selection.

Technical groupings are appropriate where the responsibility is technical: Registry Sources, receiving-domain EventHandlers, and DomainEvents Publication and Delivery. Publication and delivery preserve different transaction/failure boundaries. Not every domain needs subdivisions. Models, jobs, controllers and tests remain in their conventional Rails layers; capability folders do not rename persisted models or create new access barriers.

The retained Community domain uses Board for the mixed post feed, search and card summaries, Curations for curation details and lifecycle, FilmDebriefs for opening and accessing debriefs, Discussions for comment threads on both post types, and Membership for conduct acceptance, member profiles and access rules.

Use `Browse` for paginated queries over local collections, as in `BrowseCatalogue`, `BrowseUsers`, `BrowseFilmCollection`, `BrowseCurations` and `BrowseInitialRatingFilms`. Use source-specific names for remote searches, such as `SearchTmdbFilmsForImport`. Page names describe returned values, such as `CountedPage`. Give presentation components names that identify their role when related components sit side by side, such as `TmdbFilmSearchResultRow`, `TmdbFilmSearchResultsPanel` and `TmdbSearchResultsFrame`.

Keep closely collaborating commands, queries, calculations, AI operations, validators, value objects and assets together; group domain exceptions in the domain’s errors directory. Keep capability interiors shallow. For the planned AI artefact lifecycle, pair each public orchestrating service with a directory of its internal operations and specialists. Use a scoped shared directory only for peer capabilities with actual reuse, or place subordinate operations with the capability that encompasses them. Keep question JSON and prompt text adjacent to their consuming operations. Use the owning service’s filename stem and a numbered suffix for versioned JSON policies, such as `obtain_journal_judgment.rb` and `journal_evidence_questions_v1.json`. Rename the policy files with their service and preserve their contents and version numbers for a naming-only change. Shared provider configuration keeps its provider-oriented name. Domain behavior stays beside its owners. `TmdbMetadata` and `WikipediaContext` remain in `Registry::Sources`, and `Subscription` remains in `DomainEvents::Delivery`. The `Foundation::AI` capability owns shared native client configuration and telemetry. [AI standardisation](ai_architecture_standardisation.md#foundation-ai-and-rubyllm)

Choose a class name from its responsibility, complete interface, return value and lifecycle. A `.call` method alone does not establish whether it is an operation or information object. Avoid names that could reasonably describe both a command and its resulting artefact.

| Role | Examples and naming rationale |
| --- | --- |
| Commands/application coordinators | ScoreRatingQualities coordinates assessment and applied scores; RefreshTasteProfile coordinates one viewer's refresh/publication; AssignInitialFilmQualities records and applies initial assignments. Use actions describing outcomes. |
| Queries/calculations | FindCurrentRating and FilmIdsByTmdbVoteCount identify what is retrieved or derived. Preserve clear existing names rather than forcing grammatical uniformity. |
| Information/results | NoteComparison calculates once in its constructor and exposes changes, retained notes and current mappings. It represents a comparison rather than a command called NoteChanges. |
| Executable AI operations | `ObtainFilmQualityJudgment` resolves support for `AssessInitialFilmQualities`. `AssessRatingQualities` coordinates the supplied journal and Profile checks conditionally. `RefreshTasteProfile` passes journal evidence and committed inference to processing, then submits the synthesis for publication. Keep internal producers and native specialists beneath the public capability. |
| Persisted domain proposals | `RatingQualityAssessment`, `FilmQualityAssessment` and `TasteProfileInference` preserve independently useful decisions and specialist results. Profile synthesis projects the accepted fields in memory. These records have different lifecycles from executable operations and applied domain results. [Agreed names](ai_architecture_standardisation.md#naming-standardisation-and-storage-compatibility) |
| Exceptions | Name the specific failure under its owning domain’s Errors namespace, preserving reason and recovery contracts. |

Use one `app/services/<domain>/errors/` directory and `Domain::Errors::Name` namespace for all domain exceptions, including capability-specific failures. For example, Ratings::Errors::QualityAssessmentFailed and Identity::Errors::ConfirmationDeliveryLimited have the same predictable home as shared domain failures. Their raising and handling collaborators still express capability ownership. Do not add errors directories inside capabilities. Keep existing component-owned transport errors such as ProviderRequest::Error.

Add functionality to an existing capability when it shares that responsibility. Introduce a new capability when a distinct, stable responsibility emerges. Do not create a directory solely for one operation or split because file count grows. Reconsider boundaries when unrelated responsibilities or independently evolving workflows accumulate. Refactor demonstrated organisational friction rather than anticipated complexity. Preserve domain ownership, shared-read permissions and intentional asynchronous mutation contracts throughout.

Service tests generally follow capability directories. Cross-capability tests can remain at the domain root; model, job, integration and system tests retain their Rails locations. The [AI composition guidance](ai_model_services_design.md#artefact-lifecycle) explains how to compare capabilities without forcing identical implementation structures.

### Cross-domain service communication

Shared-read permission governs which facts a workflow may use. Preserve viewer access and privacy. The source domain owns derived rules and query shapes that depend on its storage. Use its named operation or scope for those reads.

Wiring governs how the operation receives a permitted read. Orchestration services supply cross-domain Library and Registry reads as injected data or a lookup. An orchestrator can query the shared Identity account directly when it needs to coordinate authorization and locking for its own transaction.

Each domain owns changes to its durable state. When a fact from one domain should trigger a change in another, publish a domain event and let the receiving domain apply its own rules asynchronously.

Ratings discovery uses Registry's named vote-count query for ordered film IDs. Registry owns how it derives that ordering. Ratings chooses the query and owns viewer eligibility and queue admission. Library changes that affect Ratings eligibility reach it through events.

When a task adds a workflow analogous to an existing one, compare the two entry points before implementation. Review service lifecycle, transaction ownership, provider adapters, failure handling, tracing and persisted evidence. Record intentional differences in the working task and exercise both paths when changing a shared contract.

For AI workflows, request evidence through domain models or focused queries and pass it explicitly. Each producer validates and commits its own successful result. Check relevance and freshness at consumption and report contract breaches explicitly. Use individual jobs for independently retryable work. [Artefact conventions](ai_artefact_implementation_plan.md#d2--idempotent-ownership-and-compatible-reuse)

Registry and Ratings judgments use native RubyLLM judges and native usage accounting. Owning domains retain the inputs and policy provenance for newly produced artefacts in their records. Production traces carry metadata while excluding source text, private notes and provider payloads. [AI maintenance](ai_maintainer_reference.md)

Use an orchestration service whenever a workflow composes data from multiple services, within one domain or across domains. Place it alongside the services in the domain that owns the outcome and name it for that outcome. When several workflows share a capability, group them by that capability. Controllers and components call the orchestrator. Each collaborating service owns its queries, rules and transactions.

Place application components in the domain that owns what they present. Registry owns film links and posters. Shared holds the common document shell and general controls.

Views and components can orchestrate presentation and call domain services directly when they need data to render. Use the same cross-domain read rules and preserve viewer access controls. Controllers handle HTTP input and dispatch user actions to the owning domain. Rendering uses read operations, and the domain services retain their rules and transaction responsibilities.

The [AI model services design](ai_model_services_design.md) describes current patterns for orchestration, assessment and synthesis, provider execution, persisted proposals and accepted results. The [AI standardisation plan](ai_architecture_standardisation.md) governs their staged migration. The [Film Analysis proposal](film_analysis_proposal.md) describes the independent domain that will consume Foundation AI and own its analytical lifecycle.

#### Returning after an action

When a page action can return to different places, use an optional `return_to` with a fixed destination name. Carry it through the form and recovery links. The controller maps supported names to Rails route helpers and uses its default when the value is absent. Ratings also uses its default for unsupported values. Known-film Library actions reject unsupported values before applying changes. Use the authorised film to build a film-specific destination. The form can use the same destination for its Back link. See [Ratings return destinations](ratings_targeted_entry.md#return-destinations).

#### Preparing data and permissions for the UI

- When a page needs several domain reads, let its read operation assemble the records, collections and permissions. Pass records already loaded for the request into the reads that use them. Put empty-collection handling, ordering and preloading in the query that owns the collection. Account → Community uses `ReadProfileSettings` to compose its data and `BrowseMemberBlocks` to return the viewer's own block list.
- Ask the owning model whether an action can be offered, then enforce the rule again against current state when the action runs. Use the same model predicates for shared rules and preserve each action's specific failures. In the retained Community UI, a public profile uses `CommunityUser#can_block_member?` for its Block control. The block write checks posting access and the target under the account locks.
- Use a named interface when different models supply the same information to an operation. A concern can make that shared role visible on each model. Resolve optional records at the query or helper that consumes them. Document what a missing value means and fail explicitly when a model omits a required accessor. `Blockable#member_id_for_blocking` allows an unattributed curation to return nil and requires an explicit implementation from models with a different ownership accessor.

Home composes viewer-owned previews and actions through each domain's read or application operation. A preview shows possible next work without silently admitting or responding to a candidate. Collection views use context to help people filter and manage a set. Focused views keep navigation and progress near the immediate decision. Reference views use context to clarify the subject or next step. Arrange the presentation around the viewer's goal while delegating writes to the owning domain.

#### Required locks, cross-domain reads and collaborators

- **Required lock.** The transaction owner acquires the lock and holds it through the dependent work. Pass the freshly locked record to the operation with an explicit lock precondition. A `load_user:` callback can silently substitute an ordinary read and obscure who guarantees the lock. `ChooseInitialRatingFilms` and `ReplenishRatingQueue` each lock the account in their own transaction and pass the active account to the Ratings queue operation.
- **Cross-domain read during an operation.** When the consuming operation determines the inputs or when the read must run, it yields the inputs. The orchestrator calls the owning domain’s query and returns its result through the block. The consumer applies its own rule. `SelectCandidates` yields the shortfall only when the pending queue cannot fill the requested slots. `ReplenishRatingQueue` and `PreviewCandidates` supply the shared `FindCatalogueCandidates` read, which applies Ratings exclusions to Registry’s vote-count ordering. Film Debrief visibility uses the same pattern for a Library Watched lookup. Supply data already available to the orchestrator when it satisfies the consumer’s freshness requirements.
- **Independently meaningful collaborator.** Registry’s [`LoadFilms`](../app/services/registry/catalogue_maintenance/load_films.rb) owns batch limits, iteration and handling per-film failures. It accepts `film_loader: LoadFilm`. [`LoadFilm`](../app/services/registry/catalogue_maintenance/load_film.rb) owns one film’s import and assessment. The [batch tests](../test/services/registry/catalogue_maintenance/load_films_test.rb) substitute a callable that invokes the single-film operation with test source and assessment dependencies, exercising mixed outcomes without external calls. This substitution is within Registry. Evaluate each loader argument against the responsibility it delegates and the guarantees its caller needs.

### Asynchronous domain events

Library, Ratings and Recommendations coordinate through durable events. The source commits its state and outbox event together. Each subscriber commits its own state and receipt separately. This preserves ownership and tolerates a short delay between source and downstream changes. The [event contract](domain_events.md) owns ordering and recovery semantics. Foundation uses GoodJob and PostgreSQL for transport.

[Domain events](domain_events.md) owns the publication and subscription map, schemas, ordering, recovery and retention. Library publishes Watchlist and Watched transitions, including removals. Initial Ratings submission publishes `RatingSubmitted`. Recommendations publishes `RecommendationAccepted`. Rating revisions, dismissals and rejections remain local. An explicit Library shortcut delegates the requested mutation to Library. Follow-up effects use the agreed events.

Ratings preserves its own history and distinguishes known watched awaiting rating from unknown films needing a seen/unseen prompt. Consumers retain provenance and never erase a saved rating due to a delayed contradictory Library event. Completed-rating handling is a system workflow with explicitly defined duplicate/reconciliation behaviour; it does not change public user-action failure semantics. No subscriber recreates a source action just because it received the resulting fact.

Events can arrive after the viewer has acted elsewhere. Recheck current ownership and state before reacting. A late contradictory viewing event cannot undo the viewer's saved rating. Recommendation admission and match have their own [read and queue contract](recommendations_design.md#current-match-and-admission).

## Transactions, locks and freshness

Establish freshness at the boundary that needs it. Review which transaction owns the write, which rows it locks and in what order, and whether the lock survives through the operation. A loaded Rails association or a true `persisted?` result cannot establish that the row still exists or that this caller holds its lock. Community's profile-write operation locks the account first, then loads its Community profile through that freshly locked account. The caller owns the permission and missing-profile outcome. For Film Debrief writes, the later locks are Watched entry and debrief, in that order.

- **When reuse is valid.** The caller holds the same account lock through the callee's write in the enclosing transaction. On a curation shortcut, Community locks the account, then the curation, checks nomination visibility, and hands that account to Library. Library keeps its activity check and savepoint. The standalone Library entry point loads and locks the account identified by its `user_id:` argument. Both paths use the same Library mutation for the chosen action.
- **When reuse improves the design.** Recommendation acceptance already holds the response owner’s account lock and passes that account to Foundation for the outbox write. Library and Ratings derive event owners from `LibraryFilm#user_id` and `Rating#rating_film.user_id`. They keep ID-based publication so their models have one authoritative owner and no second account argument.
- **When freshness starts again.** Dispatch and delivery begin later transactions. Each locks and checks the account for its own work. Closure can commit between publication, dispatch and delivery.

[Freshness rules](../AGENTS.md#object-roles-and-behaviour) · [Community profile transaction](../app/services/community/membership/with_profile_for_update.rb) · [Recommendation response](../app/services/recommendations/record_film_response.rb) · [Foundation lock decisions](domain_events.md#decision-and-boundaries)

Business entities own artefacts produced in service of them. Artefact lineage follows the exact upstream inputs. A business revision records accepted results, including when compatible intermediate artefacts are reused across revisions. A stable owner can exist with intermediate work before the first acceptance. In the Profile lifecycle, availability comes from a published revision. [Business ownership and authoritative reads](ai_artefact_cutover_design.md#business-ownership-and-authoritative-reads)

## System verification

Test domain-owned mutations through public entry points. Include authorisation, reject or retry outcomes, transaction rollbacks, current-versus-stale inputs, and durable event delivery as applicable. Use database constraints for persisted invariants. The Rails and browser suite commands are in [development](development.md#setup-and-verification). Use the [AI lifecycle and verification rules](ai_model_services_design.md#verification) for model integrations.


<a id="current-provider-decision--18-october-2026"></a>

## Catalogue source boundary

Registry uses TMDB for identity, metadata and media references and stores verified provider provenance under Glutton-owned film IDs. Its source adapter validates required identity fields and handles optional provider data behind named readers. Current film-quality assessments use independently sourced Wikipedia narrative. Keep TMDB content out of model inputs and retain the replacement path if access changes. The [dated content review](operations/third_party_content_review.md) owns the provider and rights decisions.

Keep licensed art replaceable and provide a usable fallback when no asset is available. Verify trailer identity, language and supported embed before displaying it. Preserve attribution and distinguish a provider reference from confirmed availability in a particular territory.

## Application observability

Application code describes what happened within a business operation. ActivityMonitoring determines how that information is represented, correlated and exported. Use `ActivityMonitoring.operation` for explicit operation boundaries. Record business outcomes and allow-listed operational metadata through that interface, including intention-revealing methods such as `registration_unavailable` for common events. Use the yielded operation handle when evidence belongs to a particular operation. The handle works when monitoring is unavailable.

Prefer intent methods for recurring fixed events such as `search_films`, `already_assessed` and `superseded`. Use generic reporting where a caller determines the outcome or metadata, including on a specific `Operation` handle. Keep named business activities and outcomes as constants and define fixed operation names in the owning workflow. Pass domain results directly when an operation already returns an outcome. ActivityMonitoring owns the mapping to exported names and values.

Business operations retain their own context across nested work and native model instrumentation. ActivityMonitoring resolves the current business operation and translates expected failures into outcome metadata. Unexpected failures retain an error status and sanitized error type. Observe operation results independently from domain error propagation and persistence.

Persist and propagate correlation references as strings at asynchronous boundaries. ActivityMonitoring translates them into parent and related trace relationships and deliberately detaches dispatcher wakeups that serve unrelated events. Native inference spans inherit the active business context. The recorded correlation reference links the proposal to the trace. Monitoring infrastructure owns business span lifecycle, attribute names, exporter configuration and privacy filtering. [Operational tracing](operations/third_party_services.md#native-ai-traces)

RubyLLM owns inference execution, lifecycle, transport and native usage accounting. ActivityMonitoring owns business observability and correlation. Registry and Ratings own their proposal provenance and acceptance. Current workloads persist inference provenance on domain judgments or Profile inference. Foundation execution, attempt and content records remain available for historical investigation and account deletion. [Persistence and recovery](ai_maintainer_reference.md#persistence-and-recovery)
