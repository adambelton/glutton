import csv
import json
from pathlib import Path
import sqlite3
import subprocess
import sys
import tempfile
import unittest

from snapshot import NAME


class SnapshotRefreshTest(unittest.TestCase):
    def test_refresh_is_complete_and_preserves_previous_file_on_failure(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            manifest = dict(format=1, database="fixture", read_only="on", schema_version="1",
                            extracted_at="2026-01-01T00:00:00.38257+00:00", films=2, classified=1,
                            qualities=1, links=1, categories=1, evaluations=0)
            rows = [
                ("category", [1, "Category", 3, 1, 0]),
                ("quality", [2, 1, "Quality", None, None, 0]),
                ("film", [3, "Classified", None, None, None, {}, {}, [[5, 2, None]]]),
                ("film", [4, "Unclassified", None, None, None, {}, {}, []]),
            ]
            source = root / "fixture.csv"

            def refresh(records):
                with source.open("w", newline="") as stream:
                    writer = csv.writer(stream)
                    writer.writerow(("kind", "payload"))
                    writer.writerows((kind, json.dumps(payload)) for kind, payload in
                                     [("manifest", manifest)] + records)
                return subprocess.run([sys.executable, str(Path(__file__).with_name("snapshot.py")),
                                       "--csv", str(source), "--database", "fixture",
                                       "--directory", str(root)], capture_output=True, text=True)

            result = refresh(rows)
            self.assertEqual(result.returncode, 0, result.stderr)
            destination = root / NAME
            with sqlite3.connect(destination.as_uri() + "?mode=ro", uri=True) as db:
                self.assertEqual(db.execute("SELECT count(*) FROM films").fetchone(), (2,))
                self.assertEqual(db.execute("SELECT support FROM links").fetchone(), (None,))
            first = destination.read_bytes()
            for invalid in (rows[:-1], [rows[0], ("quality", [2, 77, "Quality", None, None, 0]), *rows[2:]]):
                self.assertNotEqual(refresh(invalid).returncode, 0)
                self.assertEqual(destination.read_bytes(), first)
            manifest["read_only"] = "off"
            self.assertNotEqual(refresh(rows).returncode, 0)
            self.assertEqual(destination.read_bytes(), first)
            manifest["read_only"] = "on"
            rows[-1][1][1] = "Refreshed"
            self.assertEqual(refresh(rows).returncode, 0)
            with sqlite3.connect(destination.as_uri() + "?mode=ro", uri=True) as db:
                self.assertEqual(db.execute("SELECT title FROM films WHERE id=4").fetchone(), ("Refreshed",))

            manifest["evaluations"] = 1
            rows[2][1][-1] = [[5, 2, 6]]
            evaluation = [6, 3, manifest["extracted_at"], "model", {"version": "v1"}, 0.6, {},
                          {"2": 0.8, "7": 0.7}, [2], [{"id": 1}], [{"id": 2, "quality_category_id": 1}],
                          None, None, "completed", "Classified", None]
            rows.append(("evaluation", evaluation))
            result = refresh(rows)
            self.assertEqual(result.returncode, 0, result.stderr)
            with sqlite3.connect(destination.as_uri() + "?mode=ro", uri=True) as db:
                self.assertEqual(db.execute("SELECT evaluation_id,support FROM links").fetchone(), (6, 0.8))
            generated = destination.read_bytes()
            evaluation[8].append(7)
            evaluation[10].append({"id": 7, "quality_category_id": 1})
            self.assertIn("Selection and accepted membership differ", refresh(rows).stderr)
            self.assertEqual(destination.read_bytes(), generated)


if __name__ == "__main__":
    unittest.main()
