#!/usr/bin/env bash
# Bump the single-source release version in version.json, then propagate it to
# macOS project.yml/Info.plist inputs, Windows csproj/installer/assembly
# manifest and Android build.gradle.kts via scripts/sync_version.py.
#
# Usage: scripts/bump-version.sh <version> [build]
#   version  Numeric MAJOR.MINOR.PATCH, greater than current.
#   build    Optional positive build number / Android versionCode. If omitted,
#            both increment by one (versionCode stays >= buildNumber).
set -euo pipefail
cd "$(dirname "$0")/.."
if [ $# -lt 1 ] || [ $# -gt 2 ]; then
    echo "Usage: scripts/bump-version.sh <version> [build]" >&2
    exit 2
fi
python3 - "$1" "${2:-}" <<'PY'
import json
import re
import subprocess
import sys
from pathlib import Path

version = sys.argv[1].strip()
build_arg = sys.argv[2].strip()
if not re.fullmatch(r"\d+\.\d+\.\d+", version):
    raise SystemExit(f"Invalid version '{version}' (expected MAJOR.MINOR.PATCH).")
if build_arg and (not build_arg.isdigit() or int(build_arg) <= 0):
    raise SystemExit(f"Invalid build '{build_arg}' (expected a positive integer).")

path = Path("version.json")
data = json.loads(path.read_text(encoding="utf-8"))
old_version = str(data["version"])
old_build = int(data["buildNumber"])
old_code = int(data.get("androidVersionCode", old_build))


def parts(value: str) -> list[int]:
    return [int(part) for part in value.split(".")]


a, b = parts(version), parts(old_version)
count = max(len(a), len(b))
a += [0] * (count - len(a))
b += [0] * (count - len(b))
if a <= b:
    raise SystemExit(f"Version {version} must be greater than current {old_version}.")

if build_arg:
    new_build = int(build_arg)
    new_code = int(build_arg)
    if new_build <= old_build or new_code <= old_code:
        raise SystemExit(
            f"Build {new_build} must be greater than current build {old_build} "
            f"and Android versionCode {old_code}."
        )
else:
    new_build = old_build + 1
    new_code = max(old_code + 1, new_build)

data["version"] = version
data["buildNumber"] = new_build
data["androidVersionCode"] = new_code
path.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
subprocess.run([sys.executable, "scripts/sync_version.py"], check=True)
print(
    f"macOS/Windows {old_version} (build {old_build}) -> {version} (build {new_build})\n"
    f"Android {old_version} (versionCode {old_code}) -> {version} (versionCode {new_code})"
)
PY
