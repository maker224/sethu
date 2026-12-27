#!/usr/bin/env bash
# Build/test the Windows Avalonia preview and publish a self-contained win-x64 .exe.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REPO="$(cd "$ROOT/.." && pwd)"
cd "$ROOT"

DOTNET="${DOTNET:-dotnet}"
if ! command -v "$DOTNET" >/dev/null 2>&1; then
  for candidate in "$HOME/.dotnet/dotnet" "/usr/local/share/dotnet/dotnet" "/c/Program Files/dotnet/dotnet"; do
    if [ -x "$candidate" ]; then DOTNET="$candidate"; break; fi
  done
fi
if ! command -v "$DOTNET" >/dev/null 2>&1 && [ ! -x "$DOTNET" ]; then
  echo "dotnet SDK 8 not found. Set DOTNET=/path/to/dotnet" >&2
  exit 2
fi

VERSION="${1:-$(sed -n 's/^[[:space:]]*MARKETING_VERSION:[[:space:]]*"\(.*\)"/\1/p' "$REPO/project.yml" | head -1)}"
if [ -z "$VERSION" ]; then echo "Could not determine version from project.yml" >&2; exit 2; fi

"$DOTNET" test tests/Sethu.Windows.Core.Tests/Sethu.Windows.Core.Tests.csproj -c Release -v minimal
rm -rf dist/win-x64
"$DOTNET" publish src/Sethu.Windows.App/Sethu.Windows.App.csproj \
  -c Release -r win-x64 --self-contained true \
  -p:PublishSingleFile=true \
  -p:IncludeNativeLibrariesForSelfExtract=true \
  -p:EnableCompressionInSingleFile=true \
  -p:DebugType=None -p:DebugSymbols=false \
  -o dist/win-x64

ARTIFACT="$REPO/dist/Sethu-${VERSION}-win-x64-preview.exe"
mkdir -p "$REPO/dist"
cp dist/win-x64/Sethu.exe "$ARTIFACT"
(
  cd "$REPO/dist"
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "Sethu-${VERSION}-win-x64-preview.exe" > "SHA256SUMS-windows-preview.txt"
  else
    shasum -a 256 "Sethu-${VERSION}-win-x64-preview.exe" > "SHA256SUMS-windows-preview.txt"
  fi
)
ls -lh "$ARTIFACT"
cat "$REPO/dist/SHA256SUMS-windows-preview.txt"
