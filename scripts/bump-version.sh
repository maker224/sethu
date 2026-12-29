#!/usr/bin/env bash
# Bump the release version consistently across macOS (project.yml) and Android
# (Android/app/build.gradle.kts), including the build number / Android
# versionCode. Every downloadable update must use a new version (and a
# monotonically increasing build/versionCode) so in-app update checks and
# Android package upgrades work correctly.
#
# Usage: scripts/bump-version.sh <version> [build]
#   version  Numeric marketing version, e.g. 1.2.3. Must be greater than the
#            current version so an updated app displays a changed version.
#   build    Optional positive integer build number / Android versionCode.
#            If omitted, both are incremented by one.
set -euo pipefail
cd "$(dirname "$0")/.."

if [ $# -lt 1 ] || [ $# -gt 2 ]; then
    echo "Usage: scripts/bump-version.sh <version> [build]" >&2
    exit 2
fi

VERSION="$1"
BUILD="${2:-}"
if ! [[ "$VERSION" =~ ^[0-9]+(\.[0-9]+)*$ ]]; then
    echo "Invalid version '$VERSION' (expected numeric form like 1.2.3)." >&2
    exit 2
fi
if [ -n "$BUILD" ] && ! [[ "$BUILD" =~ ^[0-9]+$ && "$BUILD" -gt 0 ]]; then
    echo "Invalid build '$BUILD' (expected a positive integer)." >&2
    exit 2
fi

python3 - "$VERSION" "$BUILD" <<'PY'
import re
import sys

version = sys.argv[1]
build_arg = sys.argv[2].strip()

project_path = "project.yml"
gradle_path = "Android/app/build.gradle.kts"

with open(project_path, encoding="utf-8") as f:
    project = f.read()
with open(gradle_path, encoding="utf-8") as f:
    gradle = f.read()

marketing_re = re.compile(r'(^[ \t]*MARKETING_VERSION:[ \t]*")([^"]*)(")', re.M)
build_re = re.compile(r'(^[ \t]*CURRENT_PROJECT_VERSION:[ \t]*")([^"]*)(")', re.M)
android_name_re = re.compile(
    r'(val sethuVersionName = \(project\.findProperty\("sethuVersionName"\) as String\?\) \?: ")([^"]*)(")'
)
android_code_re = re.compile(
    r'(val sethuVersionCode = \(project\.findProperty\("sethuVersionCode"\) as String\?\)\?\.toIntOrNull\(\) \?: )(\d+)'
)

marketing = marketing_re.search(project)
mac_build = build_re.search(project)
android_name = android_name_re.search(gradle)
android_code = android_code_re.search(gradle)
if not marketing or not mac_build or not android_name or not android_code:
    raise SystemExit(
        "Could not locate version fields in project.yml or Android/app/build.gradle.kts"
    )

old_marketing = marketing.group(2)
old_mac_build = int(mac_build.group(2))
old_android_name = android_name.group(2)
old_android_code = int(android_code.group(2))


def compare_versions(left, right):
    left_parts = [int(part) for part in left.split(".")]
    right_parts = [int(part) for part in right.split(".")]
    count = max(len(left_parts), len(right_parts))
    left_parts += [0] * (count - len(left_parts))
    right_parts += [0] * (count - len(right_parts))
    for lpart, rpart in zip(left_parts, right_parts):
        if lpart != rpart:
            return -1 if lpart < rpart else 1
    return 0


if compare_versions(version, old_marketing) <= 0:
    raise SystemExit(
        f"Version {version} must be greater than current {old_marketing}. "
        "Updated downloadables need a new version so the in-app update shows a changed version."
    )

if build_arg:
    new_build = int(build_arg)
    new_code = new_build
    if new_build <= old_mac_build or new_code <= old_android_code:
        raise SystemExit(
            f"Build {new_build} must be greater than current build {old_mac_build} "
            f"and versionCode {old_android_code}."
        )
else:
    new_build = old_mac_build + 1
    new_code = old_android_code + 1

project = marketing_re.sub(lambda m: m.group(1) + version + m.group(3), project, count=1)
project = build_re.sub(lambda m: m.group(1) + str(new_build) + m.group(3), project, count=1)
gradle = android_name_re.sub(lambda m: m.group(1) + version + m.group(3), gradle, count=1)
gradle = android_code_re.sub(lambda m: m.group(1) + str(new_code), gradle, count=1)

with open(project_path, "w", encoding="utf-8") as f:
    f.write(project)
with open(gradle_path, "w", encoding="utf-8") as f:
    f.write(gradle)

print(
    f"macOS {old_marketing} (build {old_mac_build}) -> {version} (build {new_build})\n"
    f"Android {old_android_name} (versionCode {old_android_code}) -> {version} (versionCode {new_code})"
)

# Also keep Windows preview/installer version metadata in sync.
import pathlib
win_files = {
    "Windows/src/Sethu.Windows.App/Sethu.Windows.App.csproj": [
        (r"<Version>[^<]+</Version>", f"<Version>{version}</Version>"),
        (r"<AssemblyVersion>[^<]+</AssemblyVersion>", f"<AssemblyVersion>{version}.{new_build}</AssemblyVersion>"),
        (r"<FileVersion>[^<]+</FileVersion>", f"<FileVersion>{version}.{new_build}</FileVersion>"),
        (r"<InformationalVersion>[^<]+</InformationalVersion>",
         f"<InformationalVersion>{version}-windows-preview</InformationalVersion>"),
    ],
    "Windows/src/Sethu.Windows.App/app.manifest": [
        (r'assemblyIdentity version="[^"]+"', f'assemblyIdentity version="{version}.{new_build}"'),
    ],
    "Windows/installer/sethu.iss": [
        (r'#define MyAppVersion "[^"]+"', f'#define MyAppVersion "{version}"'),
    ],
    "Windows/src/Sethu.Windows.Core/WindowsUpdateChecker.cs": [
        (r'return "\d+\.\d+\.\d+";', f'return "{version}";'),
    ],
}
for rel, replacements in win_files.items():
    path = pathlib.Path(rel)
    if not path.exists():
        continue
    text = path.read_text(encoding="utf-8")
    for pattern, replacement in replacements:
        text = re.sub(pattern, replacement, text)
    path.write_text(text, encoding="utf-8")
PY
