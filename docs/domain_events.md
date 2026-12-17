# Asynchronous domain communication

Library, Ratings and Recommendations use durable Foundation delivery for the contracts below. Preference events and accepted-quality reassessment remain future work.

## Decision and boundaries

Owner clarification, 26 October 2026: domain boundaries are ownership boundaries, not read-access barriers. All domains may read the shared database, including another domain’s models/scopes, while respecting session/user access controls. Each domain owns its mutations, invariants and lifecycle. Read-only presentation queries do not require event-derived copies or new provider/consumer tasks. Durable events remain the agreed mechanism for existing cross-domain state-changing reactions; this clarification does not replace those workflows. For example, Library derives rated/awaiting-rating display from Ratings-owned records without storing its own rated flag.

Library, Ratings and Recommendations own their data and publish domain facts through durable asynchronous delivery. The source action commits without waiting for other domains. Briefly stale screens are acceptable; lost updates, duplicate effects and stale events reversing newer state are not. A single deployed Rails application with PostgreSQL and durable background jobs is sufficient; no external message broker or separately deployed service is required.

Publish the source change and its outbox event in one database transaction. Each consumer later commits only its own domain updates and delivery receipt. The outbox is delivery infrastructure, not the authoritative domain history or an event-sourced replacement for models. Domain rules belong in their existing models/operations. Internal calls within a domain remain ordinary synchronous Ruby calls. This decision concerns asynchronous state-changing reactions, not a ban on synchronous shared-data reads, Identity resolution or external request/response APIs.

A source can reuse an account lock for publication while the same transaction holds it through the write. Reuse improves the design when the caller already has the authoritative account and can pass it without introducing a competing owner. Recommendation acceptance does this at its publication call. The ID-based publisher acquires its own lock. Dispatch and delivery make fresh account checks in their own transactions because account closure can occur after publication.

Library publishes for the owner recorded on `LibraryFilm`. Ratings publishes for the owner recorded on the rating's `RatingFilm`. Their model signatures keep those sources of ownership and use ID-based publication. See the [boundary index](architecture_brief.md#transactions-locks-and-freshness).

Library entries represent Watchlist or Watched. Viewers can move Watched entries back to Watchlist or remove them from Library while preserving Ratings history. Completed ratings supply viewing evidence. Add to Watchlist and Mark Watched are direct Library actions.

## Implemented publication and reactions

Events name domain facts, with minimum internal user/film identity in the payload and identity/schema/source sequence in the envelope. They do not expose Library STI classification or serialized models.

| Publisher / fact | Current reaction |
| --- | --- |
| Library: FilmMarkedWatched | Ratings admits a missing candidate or releases its suppression, preserving current ratings and explicit dismissal. |
| Library: FilmAddedToWatchlist | Ratings admits or suppresses its candidate. |
| Library: FilmRemovedFromWatchlist | Ratings ensures its candidate is suppressed, preserving ratings and dismissal. |
| Library: FilmRemovedFromWatched | Ratings ensures its candidate is suppressed, preserving ratings and dismissal. |
| Ratings: RatingSubmitted | Library creates/reconciles watched state, from a missing or Watchlist entry. Already watched is ignored. An actual transition publishes a causal FilmMarkedWatched in the same receipt transaction. |

Rating replacement preserves history and emits no revision event. A later consumer need must establish its actual meaning/payload before adding one. The Library subscriptions also handle the viewer action facts described below.

The Ratings queue is oldest-first by created_at/ID, without a rating, not dismissed and not suppressed. Library watched facts do not jump the queue or clear dismissal. Explicit rating entry may bypass suppression or dismissal. There is no separate presentation/current-selection or seen/unseen-answer history.

A Library transition publishes its resulting action once. Stream identity is per user/film and survives Library row removal/recreation. See the [Library publication contract](#library-event-publication), [Ratings publication contract](#ratings-event-publication) and [operations](domain_event_operations.md) for exact payloads, stream identity and recovery.

## Rating and recommendation events

Each publisher records a fact about its own domain. Its state and UI are independent of any subscriber. The receiving domain treats each event as a possible transition from its current state. It applies the transition only from an allowed starting state. A valid event with no applicable transition is ignored, including when the film is unavailable. It cannot raise a domain error for a state mismatch. Investigate inconsistent data separately. Unsupported schemas and technical processing failures follow Foundation delivery handling.

| Publisher | Event | Fact | Library reaction |
| --- | --- | --- | --- |
| `ratings` | `RatingSubmitted` | The viewer submitted a rating. | Create a Watched entry or mark an existing Watchlist entry Watched. |
| `recommendations` | `RecommendationAccepted` | The viewer accepted the recommendation. | Add a Watchlist entry if there is no Library entry. |

The `RecommendationAccepted` v1 payload contains exactly the positive internal integers `user_id`, `film_id`, and `recommendation_film_id`. `RatingSubmitted` retains its existing contract. The response or rating and its event commit together. Each publisher's per-viewer, per-film stream uses `film:<internal film ID>`. The envelope supplies the event ID, source sequence, version, correlation and causation. Dismissal and rejection stay local. Add to Watchlist and Mark Watched call Library directly and do not record a rating dismissal or recommendation response.

Library reads its current state under the existing user lock. An acceptance delivered after a separate Watchlist addition and removal adds the film again if there is no entry. The owner confirmed this behavior for the initial release. It ignores duplicate or inapplicable facts, including a Watchlist addition for a Watched film. It publishes `FilmAddedToWatchlist` or `FilmMarkedWatched` only when a change occurs and propagates the source correlation and causation. Foundation records delivery receipts, retries technical failures and skips inactive owners. A receipt describes delivery of an event to a subscriber.

Recommendations sets `suppressed` on `RatingSubmitted`, `FilmMarkedWatched`, and `FilmAddedToWatchlist`. `FilmRemovedFromWatchlist` discards a suppression-only record if the film has never been recommended and has no response. Previously recommended or answered records stay suppressed. Recommendations retains existing suppression after Watched removal. Either publisher can establish the record. Suppression never records or erases a recommendation response. Repeated facts without an applicable change are ignored, including removal with no suppression-only record to discard.

Use one ordered subscription per publisher and receiving domain. Ratings and Library streams have no guaranteed relative delivery order. Watchlist events are ordered within the Library stream. Cross-publisher ordering is deferred. A removal delivered after a rating can discard a suppression-only record until the derived Watched event arrives. The coordinated development rebuild starts with empty activity, streams and receipts. The subscriptions catch up from retained supported events using Foundation delivery. Unsupported versions fail explicitly.

## Domain event flows

### Entering Watchlist or Watched

```mermaid
flowchart LR
    Accept["Recommendations: accept"] --> Accepted["RecommendationAccepted"]
    Accepted --> Add["Library: add to Watchlist if absent"]
    Shortcut["Ratings screen: Add to Watchlist"] --> Add
    Add --> Added["FilmAddedToWatchlist"]
    Added --> SuppressRating["Ratings: create or suppress RatingFilm"]
    Added --> SuppressRec["Recommendations: create or suppress RecommendationFilm"]

    Submit["Ratings: submit rating"] --> Submitted["RatingSubmitted"]
    Submitted --> Watch["Library: mark Watched if needed"]
    Submitted --> SuppressRec
    Mark["Recommendations screen or Watchlist: Mark Watched"] --> Watch
    Watch --> Watched["FilmMarkedWatched"]
    Watched --> Queue["Ratings: create or unsuppress RatingFilm"]
    Watched --> SuppressRec
```

Ratings offers the oldest eligible candidate after delivery. Eligibility requires a candidate without a rating, suppression or dismissal. Dismiss and Reject are local actions.

### Leaving Watchlist or Watched

```mermaid
flowchart LR
    RemoveWatchlist["Library: remove Watchlist entry"] --> WatchlistRemoved["FilmRemovedFromWatchlist"]
    WatchlistRemoved --> Ratings["Ratings: ensure RatingFilm is suppressed"]
    WatchlistRemoved --> Reconsider["Recommendations: discard suppression-only record"]
    WatchlistRemoved --> Retain["Recommendations: retain suppression for previously recommended or answered films"]

    RemoveWatched["Library: remove Watched entry"] --> WatchedRemoved["FilmRemovedFromWatched"]
    WatchedRemoved --> Ratings

    Move["Library: move Watched entry to Watchlist"] --> Added["FilmAddedToWatchlist"]
    Added --> Suppression["Ratings and Recommendations: suppress"]
```

Ratings preserves ratings and explicit dismissal. A Library action publishes its event only when it changes the entry. Each subscriber writes only its own state.

## Delivery contract and failure handling

- Envelope: unique event ID, event name/schema version, owning domain, durable stream identity, monotonic stream sequence, occurred_at, correlation/causation IDs, and minimum necessary payload. No credentials, email, raw expression text or serialized Active Record objects.
- Publisher identifiers are stable constants owned by each publishing domain (for example, `Library::Events::PUBLISHING_DOMAIN`). Foundation validates presence and storage identity constraints, without a product-domain allowlist or registration step.
- Each publisher contract defines its stream granularity and ordering needs. Library uses user/film streams; user-wide preferences may require a user-level stream. Each subscriber contract defines supported historical schema versions and explicit handling of unsupported versions before implementation.
- A Library stream is per user/film, not per deletable LibraryFilm row. Sequence continuity must survive removal/recreation. Allocate versions atomically with the user-locked source write; specify persistent stream/version storage in the publisher contract.
- At-least-once delivery with independent receipts per subscriber. Domain update and unique subscriber/event receipt commit together; retry after a worker crash cannot duplicate domain effects. Source rollback leaves no deliverable event. Enqueue failure after source commit is recovered by polling the durable outbox.
- Process each subscriber's stream in order. Retry/backoff a failed predecessor without silently advancing dependent events; unrelated users/films and subscribers continue. Monitor backlog age, retries and terminal failures, and provide an explicit retry/replay procedure. Workers running in the same app do not eliminate this requirement.
- `EventDelivery` owns when a receipt is due, counts attempts, and records completion or failure. The delivery coordinator owns the locks and handler transaction. A handler failure rolls back subscriber writes before the receipt records the retry or terminal failure. Skipping an inactive owner does not count as an attempt.
- Cross-domain streams have no total order. Use source-specific versions, causal links and the conflict rules above; do not compare unrelated sequence numbers or trust timestamps to resolve races.
- Persist events even when a planned subscriber does not yet exist. Each new subscriber needs a defined bootstrap: retained events from a recorded cursor, or an owner-provided snapshot plus subsequent versions with no gap. Future subscribers must define how they consume retained events.
- Event retention/compaction must account for registered and future consumers, replay needs and privacy. Do not purge unacknowledged events simply because the initial subscriber finished. Avoid promising indefinite history retention; agree concrete policy before runtime implementation.
- Handlers lock/recheck the user before activity writes. Expired/deleted/missing owners must not be recreated by delayed events. Record a terminal skipped outcome where safe, and clean up user-owned payloads/receipts under the approved retention policy. Guest claim preserves the user ID. Infrastructure retention ownership must be decided without introducing Identity callbacks mechanically.
- No direct publisher-to-consumer synchronous fallback during outages. Show locally committed results and allow other views to converge. Receiving domains own their delivery handling.

## Handler organisation

Production reactions use `ReceivingDomain::EventHandlers::PublishingDomain::EventName`. Keep a single ordered subscription for related reactions whose order matters. Each receiving domain uses a consumer per publishing domain, such as `Library::EventHandlers::ConsumeRatingsEvent`, for validation and dispatch. Collection lookups live with Library collection management. Handlers mutate only the receiving domain through its model actions/permissions. Use explicit top-level publisher constants where nested namespaces would shadow them.

## Future contracts

Define event meaning/payload, ordering, bootstrap/delivery, duplicate/failure handling and retention before adding preference updates, accepted film-quality reassessment. Source refresh alone changes no accepted associations or user scores. Publish only when a concrete receiving-domain reaction exists; no generic workflow engine or synchronous fallback is implied.

## Publisher contracts

### Library event publication

Library publishes facts from supported Library operations. The source change and events commit together. A publication failure rolls back the operation. Library consumes completed Ratings and accepted Recommendations facts. Ratings and Recommendations consume the agreed Library events. Use named Library actions to produce source events.

#### Version 1 contract

Publisher: `Library::Events::PUBLISHING_DOMAIN` (`library`). Stream key: `film:<internal film ID>`, scoped to the internal user ID. A stream survives entry removal/recreation. Its envelope sequence is the ordering authority, not the LibraryFilm ID or timestamp.

Each payload contains exactly `user_id` and `film_id`. Identifiers are internal IDs and the user matches the stream owner. The envelope supplies event ID, schema version (`1`), sequence, occurrence time, correlation and causation. Direct actions each start their own correlation and have no causation ID.

| Event | Meaning |
| --- | --- |
| FilmMarkedWatched | Establishes viewing evidence |
| FilmAddedToWatchlist | Establishes intent, without asserting seen or unseen |
| FilmRemovedFromWatchlist | Clears watchlist classification; retains prior viewing evidence |
| FilmRemovedFromWatched | Clears watched classification and retains rating history |

Event names are frozen string constants in `Library::Events`, shared by publishers and tests. Each operation supplies its event name; payloads identify the user and film without exposing Library classification.

A transition emits one resulting action fact, without synthetic removal facts. Failed/duplicate actions emit no events. This project has no existing entries to backfill: supported operations publish events from entry creation onward.

Owner correction, 22 October 2026: removed redundant classification from v1 in place because this project has no historical data requiring compatibility. No version bump or retained-payload migration is needed. Subsequent published contract changes must respect versioning. An incompatible payload change requires a new schema version. Each future subscriber must explicitly define its historical and unsupported-version handling. Do not silently interpret unknown versions as v1. Retention and delivery remain governed by [Foundation operations](domain_event_operations.md).

Guest claim preserves stream ownership; physical owner cleanup cascades events without emitting a Library removal action.

#### Completed-rating consumption

`library.completed_ratings` consumes RatingSubmitted v1 through normal durable delivery. A missing or Watchlist entry becomes watched; already watched is ignored without publication. Derived FilmMarkedWatched facts have the same v1 payload, retain the source correlation ID and identify the source event as causation. The transition, derived event and successful delivery receipt commit together. Public MoveWatchlistToWatched permissions and duplicate failures are unchanged. See [operations](domain_event_operations.md) for retained-event catch-up and failure recovery.

The Ratings event consumer uses the event identity and user/film identifiers to manage suppression on its own RatingFilm records. Releasing suppression preserves indefinite dismissal and original queue position. See [operations](domain_event_operations.md#ratings-library-event-consumer).


### Ratings event publication

Ratings publishes first rating submissions. Library consumes these facts through `library.completed_ratings`; Recommendations consumes them through its own subscription. See the [consumer contracts](#rating-and-recommendation-events).

#### Meaning and payload

`Ratings::Events::PUBLISHING_DOMAIN` is `ratings`. `Ratings::Events::RATING_SUBMITTED` is `RatingSubmitted`, schema version **1**.

The fact means the owner explicitly completed a rating and therefore supplies viewing evidence. It does not mean Library has already updated, and it is not generated by selection, dismissal or a Library fact.

The JSON payload has exactly these keys:

| Key | Meaning |
| --- | --- |
| `user_id` | Stable internal owner ID |
| `film_id` | Shared internal Film ID |
| `rating_id` | Persisted Rating ID |
| `value` | One of `brilliant`, `pretty_good`, `not_for_me`, `garbage` |

Values are rating choices, not numeric preference weights. Localized display labels belong in `config/locales/ratings.en.yml`. No expressions, credentials or serialized model data are included. The moderate-positive value was renamed to pretty_good before production use with no stored ratings/events; the envelope, event meaning and delivery contract are unchanged. Version 1 is immutable after this preproduction baseline; incompatible changes require a new schema version.

#### Source operation and atomicity

`Ratings::RatingRecording::SubmitRating.call(user_id:, rating_film_id:, value:, notes: nil)` accepts an existing owned candidate and returns the saved Rating. It locks the fresh active owner, then the candidate. The models own submission permission, creation and original-expression validation. Rating has many rating_expressions, saved with it before publication. The operation publishes through the established `DomainEvents::Publication::Publish` contract within the same savepoint.

Missing/inactive owners raise `Identity::Errors::Unavailable`; absent/foreign candidates raise `Ratings::Errors::FilmUnavailable`. A previously rated candidate raises `Ratings::Errors::AlreadyRated`, even for an identical value. Malformed notes raise `Ratings::Errors::InvalidNotes`; overlong notes and invalid rating values raise `ActiveRecord::RecordInvalid`; validation checks the original choice before string coercion. Required valid values/references remain database constraints. First-submission duplicate rejection is model-owned and serialized by the owner/candidate locks.

A dismissed candidate may be explicitly rated. Its dismissal and creation time remain unchanged; automatic selection uses `pending` (no rating, not dismissed and not held). No Library change is performed synchronously. Revisions use the separate replacement operation below.

Validation failure, publication failure or caller rollback leaves no rating, expressions or event. After-commit wake failure follows Foundation's durable recovery contract; it does not undo committed source activity.

#### Stream and delivery

Stream identity is `(user_id, publisher: "ratings", stream_key: "film:<internal film ID>")`, independent of candidate/rating row IDs. Foundation allocates monotonic stream sequences and event UUIDs. `occurred_at` records publication time. Direct submissions start their own correlation (event ID) with no causation ID.

Delivery is at least once, ordered within a subscriber's stream, with independent consumer transactions and receipts. There is no total ordering against Library streams. Future consumers must define supported schemas, retained-event bootstrap, duplicate handling and contradiction resolution before implementation. An event retry must not be treated as another user submission. Library consumes in its own transaction; no synchronous fallback is installed.

#### Ownership and retention

Guest claim keeps the owner, candidate, rating, expression and event/stream identities. Expired/deleted owners cannot submit. Physical owner cleanup cascades candidates, ratings, rating expressions and the existing Foundation event storage; shared Film rows remain. A candidate’s foreign key prevents deletion of its film. No age-based event purge or new retention schedule is introduced.

See [Foundation operations](domain_event_operations.md) for delivery recovery and [domain communication](domain_events.md) for consumer boundaries.

#### Rating replacement

`Ratings::RatingRecording::ReviseRating.call(user_id:, rating_film_id:, previous_rating_id:, value:, notes: nil)` replaces an existing current rating. It locks the fresh active owner and exact owned candidate, then delegates replacement to RatingFilm. The result is a new Rating; the previous row retains its value and original notes unchanged. A revision replaces the notes in full. An omitted field produces a rating without notes. Repeating the same value is permitted.

`Ratings::RatingFilm#ratings` retains history; `Ratings::RatingFilm#current_rating` and `Ratings::Rating.current` select the highest Rating ID for each candidate. This derives currentness without a stored flag, including when timestamps tie or are backdated. A nonunique (rating_film_id, id) index supports the relationship and latest-rating lookup. Existing single ratings remain current. Owner/candidate locking serializes writes; there is no database uniqueness constraint restricting rating history. The normal rating operation cannot be reused to bypass revision protection.

Missing/inactive owners and missing/foreign candidates retain the submission failures above. A candidate without a rating raises `Ratings::Errors::RevisionUnavailable`. A previous ID that is not the current rating for this candidate raises `Ratings::Errors::StaleRating`, including replay after successful replacement. Concurrent replacements of one previous rating have one winner. Validation, expression persistence failure or caller rollback retains the previous current rating and creates no revision event. The browser editing destination uses this replacement operation.

Replacement publishes no event and does not advance the existing Ratings stream. Revision events are deferred until a demonstrated consumer need establishes their meaning and payload. Existing RatingSubmitted publication and its Library consumer remain unchanged; there is no new subscriber or synchronous cross-domain mutation.

Claim and cleanup retain the existing owner-bound lifecycle for all history and expressions. No history purge is added. Restoring first-rating uniqueness fails at the database constraint when any candidate has multiple ratings; PostgreSQL rolls back the migration without discarding history. There is no custom rollback guard. Rating replacement queues Ratings-owned assessment of the new version. Profile synthesis and current-score queries use current rating evidence. See [Ratings scoring and profile design](ratings_scoring_design.md).
