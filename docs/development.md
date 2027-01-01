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

For a populated pre-4C database, stop local services and follow the [separate Ratings observation and retirement gates](operations/ratings_scoring_cutover.md#two-migration-gates) before ordinary setup. A populated upgrade requires explicit retirement. For a populated pre-4D database, follow the [Profile observation and retirement procedure](operations/profile_cutover.md#migration-and-verification-gates) after 4C. Keep development isolated from `RAILS_ENV=test bin/ci`.

Use `bin/ci` for style, security, autoloading, Rails tests and the Capybara system suite. GitHub Actions runs the same checks on pull requests and pushes to main. Dependency audits use network access. The `/up` endpoint checks whether Rails boots. Synthetic AI regression tests exercise RubyLLM without live provider calls. [Provider and telemetry settings](ai_configuration.md)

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

Classify the release before merge. Render runs `bin/rails db:prepare` before web switches traffic and again before GoodJob starts. The services deploy independently and an outgoing instance can outlive its replacement. Consider old reads, writes, queued arguments, private readers and rollback even for empty tables.

### Compatible releases

Use normal CI-gated deployments when the outgoing and target builds can safely overlap on the migrated schema. For staged changes keep each release compatible.

1. Add compatible schema alongside the old representation. Check old reads and writes against it.
2. Switch consumers after any required data migration. Verify both live commits, actual retirement of old processes, a signed-in request, an affected job and runtime logs.
3. Remove the old representation in a later release once all clients and the intended fallback support its removal. An application rollback leaves schema changes in place.

### Coordinated incompatible releases

Use a reviewed maintenance window if overlap is unsafe. Record release-specific differences, SQL, expected counts, timings and stop conditions with the migration. [Registry 4B controls](operations/registry_attribution_cutover.md) require both automatic deploys held and both application processes stopped before DDL.

The [archived December 1B verification](ai_and_film_analysis_references.md#private-documentation-archive) records the exercised procedure in `operational-history/unpublished/docs/operations/ai_storage_cutover.md`. That release used Render maintenance, worker auto-deploy off, a database-free worker command and the CI-gated web pre-deploy as sole executor. Health traffic was safe for that rename. Its release receipt workflow has retired. The earlier suspension proposal lacked proof of the first resumed revision.

1. **Authorise and rehearse.** Name the decision owner, operator, reviewed revision, known-good fallback, outage budget, drain limit, recovery cutoff and recovery objective. Inventory actual PostgreSQL version, objects, grants, DDL role, volumes and provenance, queues including scheduled, interrupted and retryable work, execution locks, domain requests, events and external effects. Glutton has one hosted environment. Rehearse forward and recovery locally on a representative isolated restore with both builds, no external effects and only test work. Measure backup, restore, verification and deletion replay. Compare with read-only production inventory and previous deployment timings. Label estimates. Before downtime confirm operator access and recovery options. During the approved window prove the holds, process exits, recovery point and direct connection for the named executor before any DDL. No separate hosted rehearsal is required.
2. **Hold before merge.** Freeze unrelated releases. Record both deploy IDs, SHAs, commands, branch, shutdown deadlines and original deploy settings. Disable automatic deploys for every service that could start prematurely. Verify no queued builds, hooks or one-offs can bypass the hold. Only retain automatic web pre-deploy when expressly approved as sole executor and safe with the old web isolated. Keep required CI. Obtain separate window and merge approval after verifying the controls.
3. **Gate and drain.** Enable Render maintenance and verify both public hosts. Separately block private and bypass clients, operators, extracts, producers and schedules. Drain requests and substantive jobs. Keep compatible pending jobs and their schedules intact. Verify any remaining health traffic cannot touch affected data. Stop all incompatible consumers and prove they cannot reconnect.
4. **Verify actual isolation.** For the exercised worker hold, save the original command, set `exec sleep 1000000` with automatic deploys off, inspect queued deploys and explicitly deploy the live SHA if needed. Saving alone did not deploy in 1B and restart reused the running configuration. Verify the hold command and logs. The outgoing worker continued for about two minutes after the hold went live. Verify exit, sessions, execution locks and prepared transactions independently. Forced exits, unexplained connections or ambiguous provider work require investigation before continuing.
5. **Migrate once.** Record the exact merged SHA after main CI, recheck holds, backup and baseline, then use only the authorised executor. Prevent concurrent preparation by web, workers and operators. From a fresh direct connection verify migration version, schema, constraints, indexes, grants, identities, provenance and release-specific controls. Investigate an uncertain exit before any retry.
6. **Resume in order.** Verify the exact web SHA privately, boot health and affected reads. Stage the exact target worker SHA under the hold. Check live SHA, branch tip and pending deploys before restoring its original command. Check whether saving queued a deployment and explicitly deploy the target if needed. Verify no pending DDL, matching revisions, retirement, a completed safe job, queues, scheduled work and errors. Restore consumers, producers and traffic in controlled steps. Follow [deployment validation](operations/third_party_services.md#production-deployment-validation). After sign-off and checking pending releases, restore and verify normal automatic deployment on both services.
7. **Recover under the same holds.** Before commit verify rollback and original controls. After commit prefer forward repair where reversal risks writes. Only run a rehearsed compatible reverse migration after both consumers are isolated. Retain additive Foundation AI data needed by newer executions. For restore, preserve the failed target, validate a separate restored database, grants and matching fallback builds, replay account deletions and account for intervening writes, in-flight jobs and external effects before routing traffic. Stop at the agreed cutoff for an owner decision if integrity or recovery is uncertain.

## Accounts and mail

Set `APP_ORIGIN` to the actual application origin for registration and recovery links. Development supports localhost and the `glutton.local` alias. For the alias, map `glutton.local` to `127.0.0.1` in the local hosts file. Production uses an HTTPS origin.

Development uses in-memory mail delivery by default. Use `/rails/mailers` for local previews. For authorized live delivery, set `MAIL_DELIVERY=resend`, `MAIL_FROM` to a verified sender and `RESEND_API_KEY` in the ignored development environment or production process environment. Tests use local delivery.

Bootstrap the first superuser directly in the database after verifying the registered account. Existing superusers can grant or revoke access with `Identity::AccountAdministration::GrantSuperuser` and `Identity::AccountAdministration::RevokeSuperuser`, supplying `user_id:` and `actor_user_id:`.

Run `bin/rails identity:cleanup_expired` for one bounded pass over expired guests and pending registrations. Guest deletion cascades through viewer-owned activity and preserves shared films. Expiry blocks access independently of cleanup. Production scheduling for this command remains open. [Recurring cleanup #192](https://github.com/adambelton/glutton/issues/192)

## Retained Community workflows

Community endpoints are absent from the application router and its browser paths return 404. The test harness mounts retained routes to exercise the historical controllers. Shared navigation and forms omit Community controls. The retained alert jobs stop before enqueue or delivery. The `community:seed_protected_curation` task can still create local development fixtures. The printed post path is inaccessible in an ordinary development process.

## Background processing

See [domain event operations](domain_event_operations.md) for worker configuration and delivery diagnostics. [Model assessment reruns](assessment_reruns.md) covers automatic triggers, manual recovery and unsupported reruns. See [AI configuration](ai_configuration.md) for provider setup.

Public film imports with ready Wikipedia source context enqueue initial quality assignment on `registry_assignment`. The `bin/dev` worker includes that queue. Workers configured with an explicit queue list need to include it to process public imports.

The retained Community alert jobs used the `default` queue. The application skips Community alert delivery when a queued job runs.

### Rating quality prompt benchmark

The [synthetic cases](../test/live/rating_quality_score_cases.yml) exercise the native evidence judges. After case and credential approval, set `RATING_QUALITY_LIVE_CASE` to the approved case and supply the isolated key in `RATING_QUALITY_LIVE_TYPESAFE_API_KEY`. Run `bin/rails test test/live/rating_quality_scores_live.rb`. The diagnostic runs one configured assessment with one journal check and at most one profile check. It writes a private report under ignored `tmp/`.

### Profile synthesis live verification

[Offline context and response tests](../test/services/ratings/taste_profiling/profile_synthesis_execution_test.rb) must pass before requesting approval. Run `bin/rails test test/live/taste_profile_live.rb -n /offline/` to exercise the actual harness guard with synthetic transport. Verify the supplied dummy key and adapter reach transport, missing credentials fail locally, and the native request preserves the schema, output cap and no-storage option.

After maintainer approval, use a dedicated local test database named with the `glutton_3c_live_` prefix and an isolated OpenAI project key in `TASTE_PROFILE_LIVE_OPENAI_API_KEY`. Check project, model access and applicable provider limits separately. Budget alerts are notifications. With `TASTE_PROFILE_LIVE_APPROVED=1`, run `bin/rails test test/live/taste_profile_live.rb` for initial and incremental synthesis, exact citation remapping, and unchanged and clearing paths. The harness counts and bounds native request events at two, with zero automatic retries, one generation per refresh and a 3,200-token output cap. Check native usage, model and nullable estimate, then confirm synthetic records were removed.

The harness no longer reserves money or enforces the previous 20,000-byte verification cap. Its fixed synthetic evidence and normal workload admission limit inputs. Review provider usage after the run. Any new hosted verification run requires separate approval.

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
  tmdb_id: selected_candidate.fetch(:tmdb_id)
)
result.fetch(:film)
result.fetch(:film_quality_assessment).output
result.fetch(:film_qualities)
result.fetch(:warnings)
```

Loading must start outside a database transaction. The source lookups finish before Film creation, and import commits before quality assessment. With verified TMDB metadata and no ready Wikipedia context, the loader retains the film and returns a readiness warning without running assignment. An assessment/application failure propagates while retaining the imported Film and any recorded assessment. Zero supported qualities return a localized warning with the completed assessment and empty quality list. Existing identities are explicit conflicts, including concurrent loads. Assess an already imported film through the separate assignment operation below.

For an explicit batch, supply the complete TMDB ID list and its limits:

```ruby
summary = Registry::CatalogueMaintenance::LoadFilms.call(
  tmdb_ids: selected_tmdb_ids,
  maximum_films: 10
)
summary.fetch(:loaded_film_ids)
summary.fetch(:warnings)
summary.fetch(:limits)
```

The entire list is validated and copied before work starts. The operation accepts at most `maximum_films`. Duplicate IDs remain explicit conflicts and count toward the list limit. `limits` reports the validated film count and its maximum judgment count. Each eligible film can make one judgment.

The batch runs films independently in list order, reports each import/assessment/unexpected failure or zero-quality warning, and continues. `loaded_film_ids` contains only films that finished with qualities. Warnings identify the TMDB ID and the persisted Film ID when available, without raw private exception text. `Registry::Film.without_qualities` finds imported films requiring assessment or intervention. Independent workers can call `LoadFilm` for individual films; no scheduler, automatic catalogue execution or process pool is installed.

## Assign initial film qualities

Configure `TYPESAFE_API_KEY` in the ignored development environment. Registry uses ActivityMonitoring and native RubyLLM for metadata-only business and inference spans in Honeycomb. The quality vocabulary must already be seeded and the film must have usable imported source data. From Rails console:

```ruby
result = Registry::QualityManagement::AssignInitialFilmQualities.call(film_id: film.id)
result.fetch(:film_qualities)
result.fetch(:film_quality_set) # nil when no quality was selected
assessment = result.fetch(:film_quality_assessment)
assessment.film_quality_judgment.probabilities
assessment.selected_quality_ids # derived from selection decisions
```

The service pins `jev-1.14.0` and uses the retained contextual-support questions. Code selects support >=0.60 within each category's maximum, descending support then Quality ID for ties. Category weights do not affect membership; ceilings are maxima. Initial assignment makes one bundled support request on a judgment miss and collects no paragraph references. The request includes the film title, Wikipedia paragraphs and the evidence policy. The stored TMDB overview is retained in the source snapshot. Only the linked judgment stores the support map. Observed baselines have no inference evidence. Explicit manual-review evidence collection is deferred and should use one bundled request unless measured cost or provider limits justify splitting. Model judgments still need inspection; support is not an enjoyment score or proof of correctness.

The [Registry assessment and execution link](ai_maintainer_reference.md#storage-and-compatibility) identifies the IDs to inspect during diagnosis. Keep requests, responses and source payloads out of operational logs.

Registry refuses assignment when a current set exists, including an empty one. Provider work precedes short write locks. Changed sources or vocabulary and intervening assignments can prevent application. A failed association write rolls back the new links and retains the completed domain assessment. For provider failures, inspect the individual GoodJob error and the metadata-only trace. Inference failure produces no new judgment or assessment. The verified retirement removes old Registry payloads. Historical Foundation records remain available for older work.

The configured native request retains the workload size and transport bounds and zero automatic retries. Review GoodJob, the domain assessment and metadata-only native traces before admitting a retry. [Recovery guidance](ai_maintainer_reference.md#persistence-and-recovery)

For approved asynchronous work, enqueue one job per distinct selected film. Check admission and record each returned job ID before continuing.

```ruby
selected_film_ids.uniq.each do |film_id|
  job = Registry::AssignInitialFilmQualitiesJob.perform_later(film_id:)
  raise ActiveJob::EnqueueError unless job
  puts [film_id, job.job_id].join(" ")
end
Registry::Film.without_qualities # films needing assessment or manual intervention
```

Discovery submits one film on `registry_assignment`. The operator example uses the default queue. A technical failure fails that individual job. Review the exact job and committed stages before an authorised retry. On interrupted scheduling, check existing deliveries before resuming. Superseded or removed work finishes without publication. Zero matches log a manual-review warning and retain an unapplied assessment. An eligible retry reuses compatible committed work. Coverage includes unassessed films and empty sets, so `without_qualities` alone cannot establish admission or schedule work. No higher minimum is implied. Synchronous `LoadFilms` retains its explicit budget and per-film warnings.

This example uses the 4B return keys. Match console and database versions. [Registry cutover and readers](ai_artefact_cutover_design.md#registry-film-quality-attribution)
