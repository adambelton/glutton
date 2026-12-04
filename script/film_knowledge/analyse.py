#!/usr/bin/env python3
"""Count cross-category triples or print the evidence matrix for a quality combination."""
import argparse
import csv
import itertools
import json
from pathlib import Path
import sqlite3
import sys

from snapshot import DEFAULT_DIR, NAME, validate


def mine(db, minimum, writer):
    categories = dict(db.execute("SELECT id, category_id FROM qualities"))
    sets = {qid: set() for qid in categories}
    for film_id, qid in db.execute("SELECT film_id, quality_id FROM links"):
        sets[qid].add(film_id)
    # Prune pairs below the requested coverage before testing their extensions.
    ids = sorted(sets)
    writer.writerow(["quality_1", "quality_2", "quality_3", "categories", "films"])
    for a, b in itertools.combinations(ids, 2):
        pair = sets[a] & sets[b]
        if len(pair) < minimum:
            continue
        for c in ids:
            if c <= b:
                continue
            span = len({categories[a], categories[b], categories[c]})
            if span > 1:
                count = len(pair & sets[c])
                if count >= minimum:
                    writer.writerow([a, b, c, span, count])


def matrix(db, ids, films, writer):
    if len(set(ids)) != len(ids) or len(ids) < 3:
        raise ValueError("Supply at least three distinct quality IDs")
    columns = [db.execute("SELECT q.name,c.name FROM qualities q JOIN categories c "
                          "ON c.id=q.category_id WHERE q.id=?", (qid,)).fetchone() for qid in ids]
    if not all(columns):
        raise ValueError("Unknown quality ID")
    marks = ",".join("?" for _ in ids)
    observations = {}
    for fid, qid, value in db.execute(f"SELECT film_id, quality_id, support FROM links WHERE quality_id IN ({marks})", ids):
        observations.setdefault(fid, {})[qid] = value
    matches = {fid for fid, links in observations.items() if len(links) == len(ids)}
    print(f"Catalogue coverage: {len(matches)}", file=sys.stderr)
    if films:
        if len(films) != 5 or len(set(films)) != 5 or not set(films) <= matches:
            raise ValueError("Five distinct films must each carry every specified quality")
        matches = set(films)
    writer.writerow(["id", "title", "release_date"] + [f"{name} ({cat})" for name, cat in columns])
    for fid, title, date in db.execute("SELECT id,title,release_date FROM films ORDER BY id"):
        if fid in matches:
            writer.writerow([fid, title, date] + [observations[fid][q] for q in ids])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--snapshot", type=Path, default=DEFAULT_DIR / NAME)
    commands = parser.add_subparsers(dest="command", required=True)
    check = commands.add_parser("check", help="validate snapshot and print its completeness report")
    check.add_argument("--database", required=True, help="expected production database name")
    mining = commands.add_parser("triples")
    mining.add_argument("--minimum", type=int, default=10)
    evidence = commands.add_parser("matrix")
    evidence.add_argument("qualities", nargs="+", type=int)
    evidence.add_argument("--films", nargs=5, type=int)
    args = parser.parse_args()
    writer = csv.writer(sys.stdout)
    with sqlite3.connect(args.snapshot.resolve().as_uri() + "?mode=ro", uri=True) as db:
        if args.command == "check":
            report = validate(db, args.database)
            report["unclassified"] = report["films"] - report["classified"]
            report["links_without_support"] = db.execute("SELECT count(*) FROM links WHERE support IS NULL").fetchone()[0]
            report["validation"] = "passed"
            print(json.dumps(report, indent=2))
        elif args.command == "triples":
            mine(db, args.minimum, writer)
        else:
            matrix(db, args.qualities, args.films, writer)


if __name__ == "__main__":
    main()
