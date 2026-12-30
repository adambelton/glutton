# Production film knowledge snapshots

Registry's extraction is one PostgreSQL SELECT. It uses one statement snapshot for every row and control total. Run it over the existing verified TLS connection to Glutton Production. The client needs SELECT on films, qualities, quality_categories, film_qualities, film_quality_sets, film_quality_assessments, film_quality_judgments and the Rails schema migration version. Python 3.9+, its standard SQLite library with JSON functions, and psql with CSV output are sufficient. Rails and the development database are independent of this workflow.

Match the extractor and importer to the deployed PostgreSQL schema. Earlier deployments require the prior tools. Verify SELECT on sets and judgments before switching. The 4B SELECT joins each film to its authoritative set, then to members and optional assessment. All counts and exports exclude superseded sets and unapplied assessments. SQLite format 1 retains the same tables and columns. Compare films, categories, qualities and every link ID and film/quality pair before and after migration. Baseline links lose evaluation IDs and support, so immediately after retirement the evaluation count is zero. An accepted empty set and an absent set both contribute no links.

## Create or refresh

Configure a private libpq service named `glutton-production` with the production host, database and login supplied by the operator, `sslmode=verify-full` and the trusted root certificate. Use a private password file (0600) or existing libpq authentication. Keep credentials outside the checkout. Set `GLUTTON_PRODUCTION_DATABASE` to the active database name shown in Render.

```sh
python3 script/film_knowledge/snapshot.py --service glutton-production --database "$GLUTTON_PRODUCTION_DATABASE"
```

The same command refreshes the file. It starts psql with startup files disabled and read-only transactions. The importer checks the recorded read-only state and expected database name. The libpq service selects the host. A database name by itself cannot distinguish two restores of the same source.

Alternatively, use the existing authenticated TablePlus production connection. In a dedicated session run `SET SESSION CHARACTERISTICS AS TRANSACTION READ ONLY`, then verify `SHOW transaction_read_only` returns `on`. Open `extract.sql`, run the entire SELECT with no result limit, and export all rows as UTF-8 CSV with headers, comma delimiter, standard CSV quoting and unmodified line breaks. Use a private staging directory outside the repository. Close the dedicated session afterwards or reset its read-only setting.

```sh
stage=$(mktemp -d)
# Save the TablePlus result as catalogue-export-film-knowledge.csv in that directory.
python3 script/film_knowledge/snapshot.py --csv "$stage/catalogue-export-film-knowledge.csv" --database "$GLUTTON_PRODUCTION_DATABASE"
```

Use the CLI route for unattended refreshes. The CSV route uses the identical SELECT. Both write `~/Library/Application Support/Glutton/film-knowledge/catalogue-knowledge.sqlite3` by default. Use `--directory` to select another private directory outside the checkout. Concurrent installs serialize, build a separate file, and replace the current snapshot only after verification. Open readers can finish on the previous file. Discard the staging CSV when verification succeeds.

## Inspect and analyse locally

```sh
snapshot="$HOME/Library/Application Support/Glutton/film-knowledge/catalogue-knowledge.sqlite3"
sqlite3 -readonly "$snapshot" 'SELECT data FROM manifest'
python3 script/film_knowledge/analyse.py check --database "$GLUTTON_PRODUCTION_DATABASE"
sqlite3 -readonly "$snapshot" 'SELECT id,name FROM categories ORDER BY id'
sqlite3 -readonly "$snapshot" 'SELECT id,name,match_rule,not_sufficient FROM qualities ORDER BY id'
sqlite3 -readonly "$snapshot" 'SELECT model,policy,minimum_support,count(*) FROM evaluations GROUP BY 1,2,3'
python3 script/film_knowledge/analyse.py triples --minimum 10 > "$stage/triples.csv"
python3 script/film_knowledge/analyse.py matrix 32 46 170
python3 script/film_knowledge/analyse.py matrix 32 46 170 --films 120 822 1921 1348 2866
```

Triples enumerates accepted quality intersections spanning two or more categories and counts distinct films. Matrix accepts three or more quality IDs, prints total catalogue coverage to stderr, and writes each film's recorded support to stdout. Supplying five film IDs verifies that all five carry every named quality. An empty support cell indicates an accepted association without an evaluation. Model support measures the evidence for an assignment. Viewers' reactions and the prominence of a quality are separate editorial judgments.

## Contents and checks

- Films include unclassified records, production IDs, catalogue dates, TMDB and Wikidata identifiers, metadata fetch dates, genre, country, language, stored vote count, and retained Wikipedia material with its attribution, revision and licence.
- The current quality vocabulary retains definitions, exclusions and category settings. Each accepted link preserves its production ID, film, quality and optional evaluation ID. Only evaluations referenced by accepted links are included.
- For generated links, the judgment supplies model, inference version, questions, evidence policy and probabilities. The assessment supplies threshold, ranked selections and category membership. Selected definitions combine these sources. Format 1 projects `completed` for successful assessments, `{}` for unused paragraph references and null for the unused TMDB overview. The historical Wikipedia snapshot is stored only when different from the film. Use `coalesce(e.historical_wikipedia,f.wikipedia)` after joining on film ID. Provider calls, credentials, telemetry and private user data stay outside the extract.
- Import checks source totals, classified count, unique film/quality pairs, foreign keys including evaluation-to-film identity, evaluation selection and support, source revision and SQLite integrity. The manifest records extraction time, PostgreSQL version and latest applied schema migration. Historical policies may differ despite sharing a version label; inspect the policy itself.
- Keep the dataset and any derived exports private. The directory is owner-only and the importer creates owner-only snapshot files. Retain article revision, history and licence information with excerpts. Observe original TMDB fetch dates and the project's retained-copy policy when refreshing or disposing of snapshots. See [the content review](../../docs/operations/third_party_content_review.md).
