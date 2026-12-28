#!/usr/bin/env python3
"""Add one edition to the archive. Runs on the trusted LAN box, never on the web host.

It keeps the source copy of the index (--state), uploads the two pictures and then the whole index with
core/publish/push.sh, and keeps the new index only when all three uploads worked.
"""
import argparse
import datetime as dt
import json
import os
import subprocess
import sys
from pathlib import Path

KEEP = dt.timedelta(days=30)
PUSH = Path(__file__).resolve().parents[2] / "core" / "publish" / "push.sh"


def edition_id(time, slot):
    return f"{time:%Y-%m-%d-%H%M}-{slot}"


def id_time(text):
    return dt.datetime.strptime(text[:15], "%Y-%m-%d-%H%M").replace(tzinfo=dt.timezone.utc)


def new_index(old, entry, now):
    """The entries of `old` with `entry` added, those older than 30 days dropped, newest first."""
    kept = [e for e in old if e["id"] != entry["id"]] + [entry]
    kept = [e for e in kept if now - id_time(e["id"]) < KEEP]
    return sorted(kept, key=lambda e: e["id"], reverse=True)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--state", required=True, type=Path, help="the source copy of index.json on this box")
    parser.add_argument("--png", required=True, type=Path, help="the full picture")
    parser.add_argument("--small", required=True, type=Path, help="the small JPEG of the same picture")
    parser.add_argument("--time", help="when the edition was made, ISO 8601 with offset; default: now")
    parser.add_argument("--slot", help="am, pm or an even hour h00..h22; default: am or pm by the hour of --time")
    parser.add_argument("--format", default="")
    parser.add_argument("--inspiration", default="")
    args = parser.parse_args(argv)

    now = dt.datetime.now(dt.timezone.utc)
    time = dt.datetime.fromisoformat(args.time) if args.time else now.astimezone()
    if time.tzinfo is None:
        parser.error("--time needs an offset, for example +00:00")
    local_hour = time.hour
    time = time.astimezone(dt.timezone.utc)
    slot = args.slot or ("am" if local_hour < 12 else "pm")
    if slot not in ["am", "pm"] + [f"h{hour:02d}" for hour in range(0, 24, 2)]:
        parser.error("--slot is am, pm or an even hour h00..h22")
    if now - time >= KEEP:
        parser.error("--time is older than the 30 days that the archive keeps")

    old = json.loads(args.state.read_text(encoding="utf-8"))["editions"] if args.state.exists() else []
    entry = {"id": edition_id(time, slot), "format": args.format, "inspiration": args.inspiration}
    pending = args.state.with_name(args.state.name + ".new")
    pending.write_text(json.dumps({"editions": new_index(old, entry, now)}, indent=1) + "\n", encoding="utf-8")

    push = os.environ.get("PUSH", str(PUSH))
    # The pictures first: the index never names a file that is not there.
    for local, remote in ((args.png, f"archive/{entry['id']}.png"), (args.small, f"archive/{entry['id']}-small.jpg"),
                          (pending, "archive/index.json")):
        code = subprocess.run([push, "put", str(local), remote]).returncode
        if code:
            print(f"archive-publish: upload of {remote} failed; the index is unchanged", file=sys.stderr)
            return 1
    pending.replace(args.state)
    print(entry["id"])
    return 0


if __name__ == "__main__":
    sys.exit(main())
