# Development guide

Use the [product direction](glutton-product-identity.md) to evaluate changes, the [product brief](product_brief.md) for exploratory areas, and the [implementation plan](implementation_plan.md) for delivery commitments.

## Setup and verification

Develop and test locally. Render production is the only hosted Glutton environment.

Use the Ruby version in [`.ruby-version`](../.ruby-version), the Bundler version in [`Gemfile.lock`](../Gemfile.lock), PostgreSQL 17 and Node 22 for the browser suite. PostgreSQL must be running and the local role must be able to create databases. Rails honours the standard PostgreSQL connection environment variables.

```sh
bin/setup --skip-server
bin/dev
```

Open [localhost:3000](http://localhost:3000). `bin/dev` builds styles and starts Rails and GoodJob together. Use `bin/rails tailwindcss:watch` for live CSS builds. Manual work uses `glutton_development` and automated tests use `glutton_test`. Check any `DATABASE_URL` override before setup or test commands.

Rails replays all migrations when `db:prepare` creates a database and applies pending migrations to an existing one. This installs PostgreSQL objects defined in migrations, including the Community report and notification source triggers. Schema dumps are disabled. Use `RAILS_ENV=test bin/rails db:prepare` to set up or update the test database on its own. To discard that test database and rebuild it from migrations, use `RAILS_ENV=test bin/rails db:migrate:reset`.

Use `bin/ci` for style, security, autoloading, Rails tests and the Capybara system suite. GitHub Actions runs the same checks on pull requests and pushes to main. Dependency audits use network access. The `/up` endpoint checks whether Rails boots.

GitHub Actions runs `bin/ci` in the test environment. Its setup step replays migrations on the empty PostgreSQL database, and both test suites run serially against that same database.

### Browser tests

Capybara uses Playwright Chromium for Rails system tests. Install the test dependencies and run the suite with the normal Rails command.

```sh
npm ci --prefix test/playwright
(cd test/playwright && npx playwright install chromium)
bin/rails test:system
```

On Linux, use `npx playwright install --with-deps chromium` in `test/playwright` to install the system libraries too. When updating the Ruby Playwright client, keep the npm Playwright version aligned with the client's supported CLI version.

Let Capybara wait for the expected state after navigation or a Turbo update. Check what the user can do and see, such as whether a synopsis reveals its text and collapses with Escape. Use geometry when the behaviour under test is a layout requirement, such as controls fitting on a mobile row without overlap. Compare the elements involved directly and use fixed dimensions when a specific size is part of the design contract. Use the viewport helpers to set the page size and restore it after the check.

Use Playwright's clock for browser timer behaviour. Hold a stubbed response until the test observes the pending state when checking a loading indicator.

Run with `GLUTTON_PLAYWRIGHT_TRACE=1` to retain traces from failed tests in `tmp/playwright-traces/`. The [CI workflow](../.github/workflows/ci.yml) uploads traces and screenshots when a browser test fails.

## Git workflow in Zed

Open the main Glutton checkout in Zed and keep the active task branch checked out there while working. Zed shows the files and Git status of that checkout. Use another worktree only at the owner’s explicit request.

Once the PR merges, check local changes and preserve any unrelated edits or untracked files before switching branches. Fetch `origin`, switch the main checkout to `main`, and run `git merge --ff-only origin/main`. Verify that `HEAD` matches `origin/main` and that `git status --short` shows only unrelated local work. The [repository instructions](../AGENTS.md#git-worktree-and-zed) apply this workflow to every task.

### Operational data

Keep production data, database backups, catalogue exports and exports containing user information in private storage outside the Git checkout. Use synthetic data for fixtures and examples.

For local editorial analysis, [refresh and inspect the Registry film knowledge snapshot](../script/film_knowledge/README.md). It extracts film data in one read-only statement and validates a private SQLite file before replacing the previous copy.

Git ignores common dump and export filenames. `bin/check-ignored-files` checks the Git index against the repository's `.gitignore` and runs first in `bin/ci`. It catches force-added files covered by those rules. The check uses filenames, so review staged changes before pushing, including exports saved under other names. Hosted CI runs after the push.

## Production schema changes

Render runs `bin/rails db:prepare` before switching traffic to the new web instance. The outgoing web instance can still serve requests after the migration runs. The web and GoodJob worker also deploy independently, so either service may run the previous version against the updated database. An empty table still has to support the queries issued by running code.

1. **Add the replacement schema.** Keep the existing columns and keep new constraints compatible with writes from the running web and worker. For a rename, add the replacement column alongside the original. Verify locally that the versions currently live can still perform affected reads and writes after the migration.
2. **Switch the web and worker code.** If both versions run at once, keep their reads and writes compatible for the overlap. Complete any required data migration before the new code depends on the migrated values. Verify that both services are on the intended commit, old processes have drained, a signed-in request exercises the changed path, and the worker completes an affected job. Check runtime logs for errors during the transition.
3. **Drop obsolete columns in a separate release.** Once both services have stopped using the old columns, remove them in a later migration. Confirm that the running versions and the intended rollback version can operate after removal. A Render application rollback does not reverse a database migration.

Increment 1B deployed on 16 December 2026 with a reversible metadata-only rename. The [production runbook](operations/ai_storage_cutover.md) records the coordinated cutover and rollback procedure.

### Post-deploy data jobs

The [Production post-deploy workflow](../.github/workflows/post-deploy.yml) follows successful CI on `main`. It waits for the production web and worker services to report that commit live, then starts a Render one-off job on the worker build. The Rails task verifies the build commit and migration state and records `checked_at`, `rating_assessment_jobs_queued` and `glutton_profile_refreshes_requested` once per commit. A successful check can record two zeroes. The requests and queue entries commit with the receipt. Inspect GoodJob for individual job outcomes.

Before the first production run, configure `RENDER_API_KEY` as a secret and `RENDER_WEB_SERVICE_ID` and `RENDER_WORKER_SERVICE_ID` as variables in the GitHub Actions `production` environment. Use a Render credential with access to read the production deploys and create and read one-off jobs. Retry a failed workflow after checking the two live commits. For a deploy started directly in Render or for manual recovery, verify both services are live on the same commit, then run `bin/rails 'release:enqueue_post_deploy[COMMIT]'` in the matching production worker shell. Use the full SHA.

Register domain enqueuers in [EnqueuePostDeployJobs](../app/services/foundation/enqueue_post_deploy_jobs.rb). Each enqueuer provides an `enqueue!` entry point that participates in the release database transaction, returns its work count, and raises on failure. Ratings checks the synthesis policy for Glutton Profile assessments and the journal and profile evidence policies for rating quality assessments. It records pending profile refreshes and queues rating quality reassessments. [Policy reassessment flow](assessment_reruns.md#assessment-policy-changes)

## Accounts and mail

Set `APP_ORIGIN` to the actual application origin for registration and recovery links. Development supports localhost and the `glutton.local` alias. For the alias, map `glutton.local` to `127.0.0.1` in the local hosts file. Production uses an HTTPS origin.

Development uses in-memory mail delivery by default. Use `/rails/mailers` for local previews. For authorized live delivery, set `MAIL_DELIVERY=resend`, `MAIL_FROM` to a verified sender and `RESEND_API_KEY` in the ignored development environment or production process environment. Tests use local delivery.

Bootstrap the first superuser directly in the database after verifying the registered account. Existing superusers can grant or revoke access with `Identity::AccountAdministration::GrantSuperuser` and `Identity::AccountAdministration::RevokeSuperuser`, supplying `user_id:` and `actor_user_id:`.

Run `bin/rails identity:cleanup_expired` for one bounded pass over expired guests and pending registrations. Guest deletion cascades through viewer-owned activity and preserves shared films. Expiry blocks access independently of cleanup. Production scheduling for this command remains open. [Recurring cleanup #192](https://github.com/adambelton/glutton/issues/192)

## Retained Community workflows

Community endpoints are absent from the application router and its browser paths return 404. The test harness mounts retained routes to exercise the historical controllers. Shared navigation and forms omit Community controls. The retained alert jobs stop before enqueue or delivery. The `community:seed_protected_curation` task can still create local development fixtures. The printed post path is inaccessible in an ordinary development process.

## CommunityUser staging cutover

**Historical procedure.** This records the migration used with the retired staging environment.

The cutover used one window with staging account and Community writes paused. Take a pre-cutover database backup, then run the export with the old schema. Run these commands from an application shell connected to the intended database. The export can be piped through Rails runner on the legacy release.

```sh
bin/rails runner - export /private/path/community-users.json < script/community_user_transfer.rb
# Deploy the new application and run its schema migrations.
bin/rails runner script/community_user_transfer.rb import /private/path/community-users.json
```

Bring the same private export into the post-deploy shell before importing. It contains public profile data and attribution IDs. Conduct acceptance stays on the registered account. Import checks the original IDs against the renamed CommunityUser references, restores profiles and validates the three foreign keys. It can be rerun with the same export. Check profile settings, posting eligibility and existing attribution before resuming writes. A fresh database starts with the new structure.

## Background processing

See [domain event operations](domain_event_operations.md) for worker configuration and delivery diagnostics. [Model assessment reruns](assessment_reruns.md) covers automatic triggers, manual recovery and unsupported reruns. See [AI configuration](ai_configuration.md) for provider setup.

Public film imports with ready Wikipedia source context enqueue initial quality assignment on `registry_assignment`. The `bin/dev` worker includes that queue. Workers configured with an explicit queue list need to include it to process public imports.

The retained Community alert jobs used the `default` queue. The application skips Community alert delivery when a queued job runs.

### Rating quality prompt benchmark

Run the [synthetic journal cases](../test/live/rating_quality_score_cases.yml) when changing the journal or profile scoring questions. With an approved budget and the development TypeSafe key configured, run `RATING_QUALITY_LIVE_BUDGET_USD=0.02 bin/rails test test/live/rating_quality_scores_live.rb`. The suite compares each final score and evidence source with the expected result and writes the requests and responses under the ignored `tmp/` directory. Review any mismatch before releasing a prompt change. The suite is opt-in and uses synthetic data.

## Quality vocabulary seed

After applying migrations, load the 235 provisional quality definitions and nine category defaults:

```sh
bin/rails db:migrate
bin/rails db:seed
```

The seed uses `config/quality_vocabulary.yml`, packaged from the retained baseline with original names, definitions and exclusions. Run it once against an empty catalogue: it inserts nine categories and 235 qualities in one transaction. It does not match, update or reuse existing records. An error rolls back the whole load; investigate the cause before trying again. It creates no films or film-quality associations and makes no provider calls. Film import and initial quality assignment are available separately. Bulk catalogue execution remains to build.

Qualities use immutable names and database IDs; there is no separate quality key. Categories also use names and database IDs; their names remain editable. Both seed files are plain YAML lists, with vocabulary entries referring to category names during the one-time initial load. Existing name-only qualities remain valid; when a definition or exclusion is supplied, both must be nonblank. Definitions and exclusions remain editable within the same concept. 

## Import a selected TMDB film

Configure the application read-access token in your ignored local `.env` file (development), or process environment elsewhere:

```dotenv
TMDB_API_READ_ACCESS_TOKEN=your_read_access_token
```

The separate TMDB API key is not used. Restart Rails/console after changing development configuration. Do not commit tokens or print them in console output.

After applying migrations, explicitly import one already-selected movie ID from `bin/rails console`:

```ruby
film = Registry::CatalogueMaintenance::ImportFilm.call(tmdb_id: 348)
```

Use the real import for development data as well.

Use a positive Integer, not a title, string ID or URL. This single operation retrieves TMDB details/external IDs, follows the Wikidata English Wikipedia sitelink, verifies the article's Wikidata identity, and fetches its exact revision. Verified TMDB metadata is sufficient to create the film. When the Wikipedia source is unavailable or fails verification, the import stores an empty Wikipedia context and retains any verified Wikidata ID. Callers supply no Wikipedia page ID. Search remains a separate read-only selection step.

`ImportFilm` coordinates `FetchTmdbFilm` and `FetchWikipediaContext`. Both return validated data using the selected TMDB ID, without requiring or writing a Film. The orchestrator gathers both results before constructing a Film, then calls `Registry::Film#import_with_available_sources!(tmdb_data:, wikidata_id:, wikipedia_context:)` for one atomic save. Film owns validation and field assignment through explicit arguments; there are no retrieval blocks or external storage checks. The independent fetchers can later supply fresh data to explicit on-demand update operations.

Physical column order is `id`, `title`, `release_date`, `tmdb_id`, `tmdb_metadata`, `wikidata_id`, `wikipedia_context`, `created_at`, `updated_at`.

The film retains title, nullable source release date, TMDB metadata/provenance in `tmdb_metadata`, a nullable indexed `wikidata_id`, and source material in `wikipedia_context`. That packet contains TMDB/Wikidata/page identity, language, title, revision ID/timestamp/URL, article/history URLs, retrieval time, licence name/URL and ordered `source_paragraphs` (`id`, `section`, `text`). The provider-specific JSON columns store their packets directly, without redundant `tmdb`/`wikipedia` wrappers. The Wikipedia packet retains its language-specific page/revision identity as provenance and its entity identity matches `wikidata_id`; the language-independent Wikidata identity can remain when context is purged. The current importer fetches English Wikipedia only; other languages can later resolve their articles through the same entity. Paragraph references P1… belong to that revision. Extraction preserves prose/order, normalises HTML entities/whitespace and removes citations, tables, navigation, reference/cast sections and standalone blockquotes. Readiness requires complete provenance and narrative under Plot, Synopsis, Story or Premise; it does not certify semantic completeness.

Import creates a new film only. An existing TMDB identity raises `Registry::Errors::ImportIncomplete` with stage `persistence` and reason `existing_film` before provider calls. Concurrent imports of that identity produce one success and an explicit conflict for the other caller. Existing records are never resumed, merged, refreshed or silently returned. Different film identities can fetch in parallel. Invoke import outside caller-owned write transactions.

Invalid selected IDs raise `Registry::Errors::InvalidTmdbId`. Import failures use `Registry::Errors::ImportIncomplete` with a stage, reason and TMDB ID. A failed TMDB details fetch prevents creation. A handled Wikipedia lookup or verification failure uses the empty-context fallback. Once a film exists, re-importing the same TMDB ID returns an existing-film conflict. Wikipedia context refresh needs a separate source update workflow. Unrelated validation or database failures propagate and roll back the insert. The model can purge either source packet while retaining its identifier. Readiness is derived from the stored inputs.

Each client configures its fixed HTTPS host and response-size limit on the provider-agnostic `ProviderRequest`. The transport accepts host/path/parameters/headers, parses JSON and raises sanitized transport errors; clients own response shape, API error interpretation and import-stage translation. Adding a provider requires no transport registry or provider-specific branch. Requests use a descriptive User-Agent, 5-second connect and 10-second read/write timeouts, a 30-second total request limit, streamed body caps (TMDB 2 MiB, Wikimedia 8 MiB), and no automatic retries or HTTP redirects. API-level article redirects are accepted only with matching Wikidata identity and revision/page checks. Errors omit credentials and provider bodies.

Use this operation for source-only catalogue loading and on-demand import. It creates no Library entry, rating or quality assignment. Automated tests cover fake-HTTP search/selection/import, parsing, atomic creation, failures and explicit duplicate conflicts.

### Bulk source imports

Batch provider reads wherever the API supports it. Request TMDB movie details, videos and external IDs together with `append_to_response=videos,external_ids`. Batch Wikidata sitelinks and English Wikipedia identity, rights and latest-revision queries across titles. Fetch each selected article at its exact revision and retain Registry’s per-film validation and atomic write. The single-film importer accepts source clients from the batch runner. [TMDB append to response](https://developer.themoviedb.org/docs/append-to-response) · [MediaWiki revisions API](https://www.mediawiki.org/wiki/API:Revisions)

Use one shared request limit across Wikidata and Wikipedia, including retries and individual fallbacks. Recheck the provider’s current limit before each run. The staging import used up to three concurrent Wikimedia requests and spaced request starts at least 450 ms apart, about 133 per minute at most, below the published 200 per minute for clients identified by User-Agent alone. Honour `Retry-After` on throttled responses when available and back off before retrying. [Wikimedia rate limits](https://www.mediawiki.org/wiki/Wikimedia_APIs/Rate_limits)

Resume from the manifest IDs missing in the target Registry. Verify the final IDs and source readiness, and retain unresolved provider errors by film ID. Run JEV assignment separately when its cost and scope have been agreed.

## Search TMDB for a film

From Rails console, using the same ignored `TMDB_API_READ_ACCESS_TOKEN` configuration:

```ruby
page = Registry::Sources::SearchTmdbFilms.call(query: "The Thing")
page = Registry::Sources::SearchTmdbFilms.call(query: "The Thing", page: 2, primary_release_year: 1982)
page[:candidates]
```

Search returns `{ page:, total_pages:, total_results:, candidates: }`. Each candidate contains only `tmdb_id`, `title`, optional `original_title`, nullable `release_date` (a Date), and optional `original_language`. Provider order and distinct identities are preserved. An empty candidate list is a successful zero-result page. Malformed provider data rejects the whole page instead of returning partial selection data.

Queries must be nonblank Strings of at most 200 characters after outer whitespace is stripped; internal spacing and Unicode remain intact. Page must be an Integer from 1 through 500. Optional primary_release_year must be an Integer from 1000 through 9999: it filters upstream primary release year, rather than introducing another date/year value in our catalogue. Search requests one page in en-US with adult results excluded; it does not automatically fetch further pages or details, rank/select a film, or write any catalogue records.

After explicitly choosing a candidate, pass its integer TMDB ID to the existing import operation; import still retrieves and validates details independently:

```ruby
film = Registry::CatalogueMaintenance::ImportFilm.call(tmdb_id: selected_candidate.fetch(:tmdb_id))
```

Invalid inputs raise `Registry::Errors::InvalidTmdbSearch` before credential lookup or HTTP. Search retains `TmdbConfigurationError`, `InvalidTmdbResponse` and `TmdbUnavailable` errors, with the same sanitized timeout/retry policy. Search 404 is `TmdbUnavailable` with reason `http_error`; the complete import wraps movie-details 404 as `ImportIncomplete` (`tmdb`, `not_found`). Queries, credentials and provider bodies are omitted from routine logs and errors. Search and import are available through operator commands. Automated search checks use fake HTTP. Live title/year searches selected the five films used in the development import smoke test.

## Load canonical films with initial qualities

Seed the quality vocabulary first and configure the existing TMDB, Wikipedia/Wikidata and TypeSafe credentials. `LoadFilm` coordinates the create-only source import and initial assignment in one call:

```ruby
result = Registry::CatalogueMaintenance::LoadFilm.call(
  tmdb_id: selected_candidate.fetch(:tmdb_id),
  maximum_requests: 1,
  maximum_cost_usd: 0.02
)
result.fetch(:film)
result.fetch(:film_quality_eval).output
result.fetch(:film_qualities)
result.fetch(:warnings)
```

Request and cost limits apply to TypeSafe. They are required positive integer/finite decimal bounds; decimal amounts can be Integer, Float or BigDecimal values. Loading must start outside a database transaction. The source lookups finish before Film creation, and import commits before quality assessment. With verified TMDB metadata and no ready Wikipedia context, the loader retains the film and returns a readiness warning without running assignment. An assessment/application failure propagates while retaining the imported Film and any recorded assessment. Zero supported qualities return a localized warning with the completed assessment and empty quality list. Existing identities are explicit conflicts, including concurrent loads. Assess an already imported film through the separate assignment operation below.

For an explicit batch, supply the complete TMDB ID list and its limits:

```ruby
summary = Registry::CatalogueMaintenance::LoadFilms.call(
  tmdb_ids: selected_tmdb_ids,
  maximum_films: 10,
  maximum_requests_per_film: 1,
  maximum_cost_usd_per_film: 0.02,
  maximum_cost_usd: 0.20
)
summary.fetch(:loaded_film_ids)
summary.fetch(:warnings)
summary.fetch(:limits)
```

The entire list is validated and copied before work starts. The batch rejects more than `maximum_films` or a worst-case allocation (`list size × per-film cost limit`) above the total cost ceiling, using exact decimal arithmetic. Duplicate IDs remain explicit attempts/conflicts and count toward that envelope. Unused allocations are not borrowed across films. `limits` reports the film count and maximum TypeSafe requests/cost for the validated list, rather than actual billed usage.

The batch runs films independently in list order, reports each import/assessment/unexpected failure or zero-quality warning, and continues. `loaded_film_ids` contains only films that finished with qualities. Warnings identify the TMDB ID and the persisted Film ID when available, without raw private exception text. `Registry::Film.without_qualities` finds imported films requiring assessment or intervention. Independent workers can call `LoadFilm` with their own explicit bounds; no scheduler, automatic catalogue execution or process pool is installed.

## Assign initial film qualities

Configure `TYPESAFE_API_KEY` in the ignored development environment. Registry uses application OpenTelemetry for metadata-only traces. The quality vocabulary must already be seeded and the film must have usable imported source data. From Rails console:

```ruby
result = Registry::QualityManagement::AssignInitialFilmQualities.call(film_id: film.id)
result.fetch(:film_qualities)
result.fetch(:film_quality_assessment) # persisted assessment, including request and response history
result.fetch(:film_quality_assessment).output # complete persisted judgments, policies, calls and usage
```

The service pins `jev-1.14.0` and uses the retained contextual-support questions. Code selects support >=0.60 within each category's maximum, descending support then Quality ID for ties. Category weights do not affect membership; ceilings are maxima. Initial assignment makes one bundled support request per film and collects no paragraph references. The request includes the film title, Wikipedia paragraphs and the evidence policy. The stored TMDB overview is retained in the source snapshot. New assessments retain empty paragraph evidence with a not-collected policy; historical paragraph evidence remains readable. Explicit manual-review evidence collection is deferred and should use one bundled request unless measured cost or provider limits justify splitting. Model judgments still need inspection; support is not an enjoyment score or proof of correctness.

Accepted state is persisted as `Registry::FilmQuality` records with a `film_quality_assessment` reference. Production stores the reference in `film_qualities.film_quality_assessment_id` following the [coordinated cutover](operations/ai_storage_cutover.md). Any collected paragraph evidence is stored only in the assessment output; FilmQuality exposes no evidence reader. `Registry::FilmQualityAssessment` independently retains the assessment with source/definition snapshots, ordered sent requests in `input`, received responses and call count in `output`, all probabilities, evidence, selection decisions (threshold/category ceiling/rank), model/policies, usage/cost and optional trace ID. The assessment is immutable. FilmQuality associations show what Registry applied. Use the new assessment’s `output.business_operation_id` to find its Foundation execution and provider attempt. Historical assessments can lack this field. Manual and pre-existing associations may have no assessment; no history is fabricated for them. There is no receipt or status column on Film.

Existing associations fail explicitly instead of being overwritten. Provider work precedes short write locks; changed sources/vocabulary or intervening assignments prevent application. A failed association write rolls back the new links and retains the completed assessment and technical invocation history. Stale assessments are retained but not applied. Provider failures retain a failed assessment with partial answers, safe errors and attempted-call history; requests blocked before sending are identified and excluded from the provider-call count. Usage/cost totals include validated responses only, and incomplete usage is flagged. Unparseable/transport failures have no JSON response to retain.

Requests have size/time/call/cost bounds and no automatic retries or long-context opt-in; the Foundation transport reserves a conservative cost allowance before dispatch and reconciles validated input-token usage afterward. Investigate old running executions or pending attempts before manually initiating another provider call. [Recovery guidance](ai_maintainer_reference.md#persistence-and-recovery)

For an explicit batch, enqueue the Registry job with selected IDs:

```ruby
Registry::AssignInitialFilmQualitiesJob.perform_later(film_ids: selected_film_ids)
Registry::Film.without_qualities # films needing assessment or manual intervention
```

The job logs localized structured warnings for each film with zero qualities, an assessment error or an unexpected per-film failure, then continues with later films. Zero supported qualities retain a completed assessment with an empty accepted association list; an explicit later request may assess the film again. The review query also includes films not assessed yet. Insufficient coverage currently means zero, matching that query; no higher minimum or category quota is inferred. The job does not schedule itself or automatically process the catalogue.
