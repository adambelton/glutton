# Targeted rating browser destination

Library, the film page and Rating History use the Ratings-owned destinations below. The shared Film ID identifies the film. The current session identifies the viewer.

## Link contract

Use `new_rating_path(film_id: film_id)`, which generates `GET /rating/new?film_id=<id>`. Omit `film_id` (`new_rating_path`) to present the next eligible candidate from the automatic queue. Both modes use RatingsController#new. The optional argument uses the Rails snake_case name `film_id` and is the shared internal Film ID, not a LibraryFilm or RatingFilm ID. The current signed session supplies the user; callers must not pass an owner ID.

Opening the explicit destination finds or creates the session owner’s RatingFilm before displaying the rating form. This GET admission is explicitly owner-approved: leaving the form unfinished retains an eligible candidate for a later queue session. Repeated entry reuses the same row without changing timestamps, held or dismissed. Existing Ratings holds or dismissal do not prevent explicit rating. The film does not need a Ratings candidate before the request; Ratings admits it on entry, so the link works before Library event delivery. Ratings neither queries Library nor requires a watched record.

Outcomes:

- `200`: form for the selected film, with a Back link to the return destination.
- `401`: signed-out/expired/revoked session, with sign-in/registration links. No guest is created.
- `410`: existing deleted-account response.
- `404`: missing/malformed Film ID, with the localized unavailable response.
- `409`: the viewer already rated the film. Use the editing destination for a replacement.

## Form submission

Both forms post to `rating_path` (`POST /rating`) through RatingsController#create, with a Rails CSRF token, required hidden `rating_film_id`, `value` and optional `notes`. Existing Rating::Values and notes length limit apply. Blank notes are stored as absent. Nonblank notes retain whitespace and paragraph breaks with normalized line endings. Notes are filtered from logs. The candidate ID is scoped to the session owner. User IDs, Film IDs and state attributes cannot redirect ownership or mutate candidate state.

GET entry uses Ratings::CandidateSelection::PrepareCandidate under the fresh active-owner lock to find or create the candidate. Submission uses Ratings::RatingRecording::SubmitRating and requires an existing owned RatingFilm. It never admits or recreates candidates. Rating with notes and event commit atomically; failed validation/publication leaves the previously admitted candidate available. Existing held/dismissed flags and creation time remain unchanged. The unchanged RatingSubmitted v1 fact is published atomically; Library responds asynchronously.

Success returns `303` with the saved notice and follows the [return destination](#return-destinations). Validation returns `422` with the selected film, choice and valid-shaped text preserved. Targeted forms submit the Film ID for presentation and navigation. The session and candidate ID determine ownership. Duplicate submission returns `409`. Responses use no-store handling, and Rails enforces CSRF on submission.

Automatic selection respects queue eligibility. Skip submits `POST /rating/dismiss` with a CSRF token and `rating_film_id`. `RatingsController#dismiss` delegates to the dismissal command. A missing or foreign candidate returns `404`. Repeating an ordinary dismissal returns `409`. A dismissal reopened from History has its own [Skip behaviour](#reopening-from-rating-history).

Controller/service boundary: RatingsController validates parameter shape/format and translates failures into HTTP responses. PrepareCandidate, SubmitRating and Dismiss own entity existence/ownership/freshness checks; model actions own permissions. PrepareCandidate rejects an already-rated entry. On invalid submission, FindCandidate loads the existing owned candidate under a fresh active-owner lock for rendering; it does not admit a candidate. Missing/deleted/foreign candidates remain unavailable rather than being recreated.


## Editing an existing rating

Use `edit_rating_path(film_id: film_id)` (`GET /rating/edit?film_id=<shared Film ID>`). `RatingsController#edit` reads the session owner’s existing candidate and latest rating, even when held or dismissed. A missing, malformed or foreign candidate returns `404`. An owned candidate without a rating returns `409`. Identity failures retain `401` or `410` handling.

The shared form submits `PATCH /rating` with `rating_film_id`, `previous_rating_id`, `value`, `notes` and a CSRF token. IDs are parsed as positive integers at the HTTP boundary. The previous ID identifies the rating displayed to the viewer. `Ratings::RatingRecording::ReviseRating` locks and reloads the active owner and owned candidate, then delegates replacement to the model. Success preserves historical evidence, saves the new notes and redirects with `303` to the [return destination](#return-destinations). See [rating replacement publication](ratings_event_publication.md#rating-replacement). Clearing the field saves a revision without notes.

Validation failures return 422 with safe submitted values and the original expected previous ID preserved. A malformed/missing/stale previous ID or replay returns 409 with a link to reload the current rating. Reload is explicit; neither error redisplay nor resubmission silently adopts a newer revision. Missing/foreign/deleted candidates remain 404. The caller cannot select a different owner or arbitrary redirect destination. Responses remain no-store and all application copy is localized.

The same revision flow edits the notes.

## Reopening from Rating History

Update rating uses `edit_rating_path(film_id:)`. Opening it from the recent activity sidebar replaces the main panel on the Ratings page. The drawer closes on smaller screens to reveal the editor.

Reopen uses `new_rating_path(film_id:, return_to:)` with `history` or `flow` as its return destination. It shows the first-rating form for an unrated dismissal and redirects to the existing edit route if the film has since been rated. Pending candidates and other viewers’ entries return `404`. Opening the form reads the existing record without admitting a candidate or clearing the dismissal.

The reopened first-rating card offers Save, Skip and Add to Watchlist. Skip refreshes the existing dismissal timestamp and returns to the originating view. Add to Watchlist uses the regular Ratings shortcut.

## Return destinations

Rating links and forms accept one optional `return_to` value. `flow` returns to Ratings, `history` returns to Rating History, and `film` returns to the canonical film page. Targeted forms default to the Library’s Watched view. Automatic queue submissions return to Ratings. The Back link sits below the rating card. A stale edit retains the return destination when offering to reload the current rating.
