#!/usr/bin/env python3
"""Refresh an isolated SQLite snapshot from the Registry SELECT or its TablePlus CSV."""
import argparse
import csv
from datetime import datetime
import fcntl
import json
import os
from pathlib import Path
import sqlite3
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
DEFAULT_DIR = Path.home() / "Library/Application Support/Glutton/film-knowledge"
NAME = "catalogue-knowledge.sqlite3"
APP_ID = 0x474C464B

SCHEMA = """
CREATE TABLE manifest (data TEXT NOT NULL);
CREATE TABLE categories (id INTEGER PRIMARY KEY, name TEXT NOT NULL, maximum_qualities INTEGER,
                         weight NUMERIC, lock_version INTEGER);
CREATE TABLE qualities (id INTEGER PRIMARY KEY, category_id INTEGER NOT NULL REFERENCES categories,
                        name TEXT NOT NULL, match_rule TEXT, not_sufficient TEXT, lock_version INTEGER);
CREATE TABLE films (id INTEGER PRIMARY KEY, title TEXT NOT NULL, release_date TEXT, tmdb_id INTEGER,
                    wikidata_id TEXT, metadata TEXT NOT NULL, wikipedia TEXT NOT NULL);
CREATE TABLE evaluations (id INTEGER PRIMARY KEY, film_id INTEGER NOT NULL REFERENCES films,
    assessed_at TEXT, model TEXT, policy TEXT NOT NULL, minimum_support REAL, evidence TEXT,
    support TEXT NOT NULL, selected_ids TEXT NOT NULL, historical_categories TEXT,
    selected_definitions TEXT, historical_wikipedia TEXT, revision_id TEXT, status TEXT,
    assessed_title TEXT, assessed_tmdb_overview TEXT, UNIQUE (id, film_id));
CREATE TABLE links (id INTEGER PRIMARY KEY, film_id INTEGER NOT NULL REFERENCES films,
    quality_id INTEGER NOT NULL REFERENCES qualities, evaluation_id INTEGER,
    support REAL CHECK(support BETWEEN 0 AND 1), UNIQUE(film_id, quality_id),
    FOREIGN KEY (evaluation_id, film_id) REFERENCES evaluations(id, film_id));
CREATE INDEX by_quality ON links(quality_id, film_id);
"""


def encoded(value):
    return json.dumps(value, ensure_ascii=False, separators=(",", ":"))


def read_records(db, stream):
    csv.field_size_limit(sys.maxsize)
    rows = csv.DictReader(stream)
    if rows.fieldnames != ["kind", "payload"]:
        raise ValueError("Expected CSV columns kind,payload")
    for row in rows:
        kind = row["kind"]
        record = json.loads(row["payload"])
        if kind == "manifest":
            db.execute("INSERT INTO manifest VALUES (?)", (encoded(record),))
        elif kind == "category":
            db.execute("INSERT INTO categories VALUES (?,?,?,?,?)", record)
        elif kind == "quality":
            db.execute("INSERT INTO qualities VALUES (?,?,?,?,?,?)", record)
        elif kind == "film":
            film_id, title, date, tmdb, wikidata, metadata, wiki, links = record
            db.execute("INSERT INTO films VALUES (?,?,?,?,?,?,?)",
                       (film_id, title, date, tmdb, wikidata, encoded(metadata), encoded(wiki)))
            db.executemany("INSERT INTO links VALUES (?,?,?,?,NULL)",
                           ((link_id, film_id, quality, evaluation) for link_id, quality, evaluation in links))
        elif kind == "evaluation":
            (eid, film_id, assessed_at, model, policy, threshold, evidence, support,
             selected, categories, definitions, wiki, revision, status, title, overview) = record
            if status != "completed" or not isinstance(support, dict) or not isinstance(selected, list):
                raise ValueError(f"Invalid classification evidence for evaluation {eid}")
            for qid in selected:
                value = support.get(str(qid))
                if type(value) not in (float, int) or not 0 <= value <= 1:
                    raise ValueError(f"Missing or invalid support for evaluation {eid}, quality {qid}")
            db.execute("INSERT INTO evaluations VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)",
                       (eid, film_id, assessed_at, model, encoded(policy), threshold, encoded(evidence),
                        encoded(support), encoded(selected), encoded(categories), encoded(definitions),
                        encoded(wiki) if wiki is not None else None, revision, status, title, overview))
        else:
            raise ValueError(f"Unknown record type {kind!r}")


def validate(db, database):
    manifests = db.execute("SELECT data FROM manifest").fetchall()
    if len(manifests) != 1:
        raise ValueError("Expected exactly one extraction manifest")
    manifest = json.loads(manifests[0][0])
    if (manifest["format"], manifest["database"], manifest["read_only"]) != (1, database, "on"):
        raise ValueError("Snapshot format, source database or read-only state does not match")
    # PostgreSQL drops trailing fractional zeros. Python 3.9 fromisoformat only
    # accepts three or six fractional digits, while strptime accepts one to six.
    timestamp = manifest["extracted_at"]
    pattern = "%Y-%m-%dT%H:%M:%S.%f%z" if "." in timestamp else "%Y-%m-%dT%H:%M:%S%z"
    if not manifest["schema_version"] or not datetime.strptime(timestamp, pattern).tzinfo:
        raise ValueError("Missing schema version or timezone-aware extraction date")
    for table in ("films", "links", "qualities", "categories", "evaluations"):
        if db.execute(f"SELECT count(*) FROM {table}").fetchone()[0] != manifest[table]:
            raise ValueError(f"Production count mismatch for {table}")
    if db.execute("SELECT count(DISTINCT film_id) FROM links").fetchone()[0] != manifest["classified"]:
        raise ValueError("Classified-film count mismatch")
    if db.execute("PRAGMA foreign_key_check").fetchone():
        raise ValueError("Invalid film or evaluation link")
    if db.execute("""
        SELECT 1 FROM links l JOIN evaluations e ON e.id=l.evaluation_id
        WHERE NOT EXISTS (SELECT 1 FROM json_each(e.selected_ids) WHERE value=l.quality_id)
           OR l.support IS NULL
           OR l.support IS NOT json_extract(e.support, '$."' || l.quality_id || '"') LIMIT 1
    """).fetchone():
        raise ValueError("Accepted link lacks matching evaluation selection or support")
    if db.execute("""
        SELECT 1 FROM evaluations e JOIN films f ON f.id=e.film_id
        WHERE e.revision_id IS NOT
              CAST(json_extract(coalesce(e.historical_wikipedia,f.wikipedia),'$.revision_id') AS TEXT)
        LIMIT 1
    """).fetchone():
        raise ValueError("Assessment source revision mismatch")
    for eid, selected, definitions, categories, evidence, wikipedia in db.execute("""
        SELECT e.id,e.selected_ids,e.selected_definitions,e.historical_categories,e.evidence,
               coalesce(e.historical_wikipedia,f.wikipedia)
        FROM evaluations e JOIN films f ON f.id=e.film_id
    """):
        definitions = json.loads(definitions)
        category_ids = {c["id"] for c in json.loads(categories)}
        if ({d["id"] for d in definitions} != set(json.loads(selected))
                or any(d["quality_category_id"] not in category_ids for d in definitions)):
            raise ValueError(f"Incomplete historical vocabulary for evaluation {eid}")
        references = json.loads(evidence)
        if references:
            paragraphs = {p["id"] for p in json.loads(wikipedia)["source_paragraphs"]}
            if any(not set(ids) <= paragraphs for ids in references.values()):
                raise ValueError(f"Unknown evidence paragraph for evaluation {eid}")
    if db.execute("PRAGMA integrity_check").fetchone() != ("ok",):
        raise ValueError("SQLite integrity check failed")
    return manifest


def build(path, args):
    with sqlite3.connect(path) as db:
        db.executescript(SCHEMA)
        db.execute(f"PRAGMA application_id={APP_ID}")
        if args.csv:
            with args.csv.open(encoding="utf-8-sig", newline="") as stream:
                read_records(db, stream)
        else:
            env = dict(os.environ, PGSERVICE=args.service, PGCLIENTENCODING="UTF8",
                       PGOPTIONS="-c default_transaction_read_only=on")
            with subprocess.Popen(["psql", "-X", "-q", "-w", "--csv", "-v", "ON_ERROR_STOP=1",
                                   "-f", str(HERE / "extract.sql")], stdout=subprocess.PIPE,
                                  text=True, encoding="utf-8", env=env) as child:
                try:
                    read_records(db, child.stdout)
                finally:
                    child.stdout.close()
                if child.wait():
                    raise ValueError("Production extraction failed")
        db.execute("""
            UPDATE links SET support=(
              SELECT json_extract(e.support, '$."' || links.quality_id || '"')
              FROM evaluations e WHERE e.id=links.evaluation_id
            ) WHERE evaluation_id IS NOT NULL
        """)
        return validate(db, args.database)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--service", help="verified production libpq service name")
    source.add_argument("--csv", type=Path, help="private CSV export of extract.sql")
    parser.add_argument("--database", required=True, help="expected production database name")
    parser.add_argument("--directory", type=Path, default=DEFAULT_DIR)
    args = parser.parse_args()
    directory = args.directory.expanduser().resolve()
    if HERE.parents[1] == directory or HERE.parents[1] in directory.parents:
        parser.error("Choose a private directory outside the checkout")
    os.umask(0o077)
    directory.mkdir(mode=0o700, parents=True, exist_ok=True)
    if directory.stat().st_mode & 0o077:
        parser.error("Snapshot directory must be private (mode 0700)")
    destination = directory / NAME
    with (directory / ".refresh.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if destination.exists():
            with sqlite3.connect(destination.as_uri() + "?mode=ro", uri=True) as old:
                if old.execute("PRAGMA application_id").fetchone()[0] != APP_ID:
                    parser.error("Destination already exists and belongs to another application")
        with tempfile.NamedTemporaryFile(dir=directory, prefix=".refresh-", delete=False) as tmp:
            staging = Path(tmp.name)
        try:
            manifest = build(staging, args)
            staging.replace(destination)
        finally:
            staging.unlink(missing_ok=True)
    print(json.dumps(manifest, indent=2))
    print(destination)


if __name__ == "__main__":
    main()
