"""Tests of the edition archive: run `python3 -m unittest discover -s modules/edition-archive`. All data is invented."""
import base64
import datetime as dt
import hashlib
import importlib.util
import json
import os
import re
import subprocess
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("archive_publish", HERE / "archive-publish.py")
publish = importlib.util.module_from_spec(spec)
spec.loader.exec_module(publish)
UTC = dt.timezone.utc


def ident(days_ago, now, slot="am"):
    return publish.edition_id(now - dt.timedelta(days=days_ago), slot)


class Prune(unittest.TestCase):
    def test_ages_by_name_keeps_what_it_must_and_logs_each_delete(self):
        now = dt.datetime(2030, 3, 15, 12, 0, tzinfo=UTC)
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            young, week, lone, month = (ident(d, now) for d in (6, 8, 9, 31))
            names = [f"{young}.png", f"{young}-small.jpg", f"{week}.png", f"{week}-small.jpg", f"{lone}.png",
                     f"{month}.png", f"{month}-small.jpg", "index.json", "notes.png", "2001-01-01-0000-xx.png"]
            for name in names:
                (folder / name).write_text("invented")
                os.utime(folder / name, (0, 0))  # an old mtime must not matter
            old = ident(400, now)
            (folder / f"{old}-small.jpg").symlink_to(folder / "index.json")
            # A full picture whose small copy never came goes after 30 days; a symlink is no small copy.
            orphan, linked = ident(40, now), ident(10, now)
            for name in (f"{orphan}.png", f"{linked}.png", "2001-01-01-0000-h28-small.jpg", "2001-01-01-0000-h22-small.jpg"):
                (folder / name).write_text("invented")
            (folder / f"{linked}-small.jpg").symlink_to(folder / "index.json")
            names += [f"{linked}.png", f"{linked}-small.jpg", "2001-01-01-0000-h28-small.jpg"]
            run = subprocess.run(["sh", str(HERE / "archive-prune.sh"), tmp], capture_output=True, text=True,
                                 env={**os.environ, "NOW": str(int(now.timestamp()))}, check=True)
            gone = {f"{week}.png", f"{month}.png", f"{month}-small.jpg"}
            self.assertEqual({p.name for p in folder.iterdir()}, set(names) - gone | {f"{old}-small.jpg"})
            gone |= {f"{orphan}.png", "2001-01-01-0000-h22-small.jpg"}
            self.assertEqual(sorted(run.stdout.split("\n")[:-1]), sorted(f"archive-prune: removed {n}" for n in gone))


class Publish(unittest.TestCase):
    def run_publish(self, tmp, fail_on="never", **extra):
        stub = Path(tmp) / "push.sh"
        stub.write_text(f'#!/bin/sh\nprintf "%s\\n" "$3" >> "{tmp}/log"\ncase "$3" in *{fail_on}*) exit 1 ;; esac\n')
        stub.chmod(0o755)
        args = ["--state", f"{tmp}/index.json", "--png", str(stub), "--small", str(stub)]
        for key, value in extra.items():
            args += [f"--{key}", value]
        os.environ["PUSH"] = str(stub)
        self.addCleanup(os.environ.pop, "PUSH", None)
        return publish.main(args)

    def test_pictures_first_newest_first_and_thirty_days(self):
        now = dt.datetime.now(UTC)
        with tempfile.TemporaryDirectory() as tmp:
            state = Path(tmp) / "index.json"
            state.write_text(json.dumps({"editions": [{"id": ident(31, now)}, {"id": ident(2, now)}]}))
            self.assertEqual(self.run_publish(tmp, slot="h02", format="poster"), 0)
            ids = [e["id"] for e in json.loads(state.read_text())["editions"]]
            self.assertEqual(ids[1:], [ident(2, now)])
            log = (Path(tmp) / "log").read_text().split()
            self.assertEqual(log, [f"archive/{ids[0]}.png", f"archive/{ids[0]}-small.jpg", "archive/index.json"])

    def test_a_failed_upload_keeps_the_index(self):
        with tempfile.TemporaryDirectory() as tmp:
            state = Path(tmp) / "index.json"
            state.write_text('{"editions": []}')
            self.assertEqual(self.run_publish(tmp, fail_on="small"), 1)
            self.assertEqual(state.read_text(), '{"editions": []}')
            self.assertNotIn("index.json", (Path(tmp) / "log").read_text())


class Page(unittest.TestCase):
    def test_both_policies_pin_the_script(self):
        page = (HERE / "archive.html").read_text()
        script = re.search(r"<script>(.*?)</script>", page, re.S).group(1)
        pin = "'sha256-" + base64.b64encode(hashlib.sha256(script.encode()).digest()).decode() + "'"
        self.assertIn(f"script-src {pin}", page)
        self.assertIn(f"script-src {pin}", (HERE / "Caddyfile.snippet").read_text())


if __name__ == "__main__":
    unittest.main()
