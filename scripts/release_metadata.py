#!/usr/bin/env python3
"""Build fingerprint and release metadata helpers for Sethu update checks.

The in-app update checkers compare the installed version/build/fingerprint
with the published GitHub release. Build scripts embed the source fingerprint
in the macOS app and Android APK and write the same fingerprint into the
release notes as a hidden marker:

    <!-- sethu-release: {"android":{...},"macos":{...}} -->

That lets a check detect refreshed downloadables even when the marketing
version (or build number) was not bumped.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MARKER_RE = re.compile(r"[ \t]*<!--\s*sethu-release:\s*(\{.*?\})\s*-->[ \t]*")
EXCLUDED_TOP_LEVEL = {"docs"}
EXCLUDED_FILES = {"README.md", "CHANGELOG.md", "AGENTS.md"}


def _source_paths(root: Path) -> list[str]:
    try:
        raw = subprocess.check_output(
            ["git", "-C", str(root), "ls-files", "-z", "-co", "--exclude-standard"]
        )
        return [part.decode("utf-8", "surrogateescape") for part in raw.split(b"\0") if part]
    except Exception:
        # Fallback for source tarballs without git metadata.
        paths: list[str] = []
        excluded_dirs = {".git", "dist", "build", "target", "DerivedData", "docs"}
        for path in root.rglob("*"):
            if not path.is_file():
                continue
            rel = path.relative_to(root)
            if any(part in excluded_dirs or part.endswith(".xcodeproj") for part in rel.parts):
                continue
            paths.append(rel.as_posix())
        return paths


def compute_fingerprint(root: Path = ROOT) -> str:
    digest = hashlib.sha256()
    for rel in sorted(set(_source_paths(root))):
        top = rel.split("/", 1)[0]
        if top in EXCLUDED_TOP_LEVEL or rel in EXCLUDED_FILES:
            continue
        path = root / rel
        if not path.is_file():
            continue
        digest.update(rel.encode("utf-8", "surrogateescape"))
        digest.update(b"\0")
        digest.update(path.read_bytes())
        digest.update(b"\0")
    return digest.hexdigest()[:20]


def _read_metadata(text: str) -> dict:
    metadata: dict = {}
    for match in MARKER_RE.finditer(text):
        try:
            parsed = json.loads(match.group(1))
        except json.JSONDecodeError:
            continue
        if isinstance(parsed, dict):
            metadata.update(parsed)
    return metadata


def upsert_marker(text: str, metadata: dict) -> str:
    cleaned = MARKER_RE.sub("", text)
    cleaned = re.sub(r"\n{3,}", "\n\n", cleaned).rstrip()
    payload = json.dumps(metadata, sort_keys=True, separators=(",", ":"))
    marker = f"<!-- sethu-release: {payload} -->"
    return f"{cleaned}\n\n{marker}\n" if cleaned else f"{marker}\n"


def _entry(version: str, build: int, fingerprint: str) -> dict:
    return {"version": version, "build": build, "fingerprint": fingerprint}


def cmd_fingerprint(_args: argparse.Namespace) -> int:
    print(compute_fingerprint())
    return 0


def cmd_record(args: argparse.Namespace) -> int:
    metadata: dict = {}
    if args.notes:
        notes_path = Path(args.notes)
        notes = notes_path.read_text(encoding="utf-8") if notes_path.exists() else ""
        metadata = _read_metadata(notes)
    else:
        notes_path = None
        notes = ""
    metadata[args.platform] = _entry(args.version, args.build, args.fingerprint)
    if notes_path is not None:
        notes_path.write_text(upsert_marker(notes, metadata), encoding="utf-8")

    dist_dir = Path(args.dist)
    dist_dir.mkdir(parents=True, exist_ok=True)
    metadata_file = dist_dir / f"release-metadata-{args.platform}.json"
    metadata_file.write_text(
        json.dumps({args.platform: metadata[args.platform]}, sort_keys=True, indent=2) + "\n",
        encoding="utf-8",
    )
    return 0


def cmd_merge(args: argparse.Namespace) -> int:
    metadata: dict = {}
    metadata_dir = Path(args.metadata_dir)
    if metadata_dir.is_dir():
        for path in sorted(metadata_dir.glob("release-metadata-*.json")):
            try:
                parsed = json.loads(path.read_text(encoding="utf-8"))
            except (OSError, json.JSONDecodeError):
                continue
            if isinstance(parsed, dict):
                metadata.update(parsed)
    notes_path = Path(args.notes)
    notes = notes_path.read_text(encoding="utf-8") if notes_path.exists() else ""
    metadata.update(_read_metadata(notes))
    output = Path(args.output)
    output.write_text(upsert_marker(notes, metadata), encoding="utf-8")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)

    sub.add_parser("fingerprint").set_defaults(func=cmd_fingerprint)

    record = sub.add_parser("record")
    record.add_argument("--platform", required=True, choices=["macos", "android"])
    record.add_argument("--version", required=True)
    record.add_argument("--build", required=True, type=int)
    record.add_argument("--fingerprint", required=True)
    record.add_argument("--notes")
    record.add_argument("--dist", required=True)
    record.set_defaults(func=cmd_record)

    merge = sub.add_parser("merge")
    merge.add_argument("--notes", required=True)
    merge.add_argument("--metadata-dir", required=True)
    merge.add_argument("--output", required=True)
    merge.set_defaults(func=cmd_merge)

    args = parser.parse_args()
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main())
