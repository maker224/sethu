#!/usr/bin/env bash
# Build/test the Windows Avalonia app, publish a self-contained win-x64
# preview .exe and build the per-user MSI installer with wixl when available.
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

python3 "$REPO/scripts/sync_version.py" --check >/dev/null
VERSION="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["version"])' "$REPO/version.json")"
BUILD="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["buildNumber"])' "$REPO/version.json")"
if [ -n "${1:-}" ] && [ "$1" != "$VERSION" ]; then
  echo "Version mismatch: requested $1 but version.json is $VERSION." >&2
  exit 2
fi

"$DOTNET" test tests/Sethu.Windows.Core.Tests/Sethu.Windows.Core.Tests.csproj -c Release -v minimal
rm -rf dist/win-x64
"$DOTNET" publish src/Sethu.Windows.App/Sethu.Windows.App.csproj \
  -c Release -r win-x64 --self-contained true \
  -p:PublishSingleFile=true \
  -p:IncludeNativeLibrariesForSelfExtract=true \
  -p:EnableCompressionInSingleFile=true \
  -p:DebugType=None -p:DebugSymbols=false \
  -o dist/win-x64

mkdir -p "$REPO/dist"
ARTIFACT="$REPO/dist/Sethu-${VERSION}-win-x64-preview.exe"
cp dist/win-x64/Sethu.exe "$ARTIFACT"

# Optional Authenticode signing placeholders for CI (no certificate required locally).
# Set SETHU_WINDOWS_PFX + SETHU_WINDOWS_PFX_PASSWORD (and signtool on PATH) to sign.
sign_windows_artifact() {
  local file="$1"
  local signtool=""
  if command -v signtool >/dev/null 2>&1; then
    signtool="$(command -v signtool)"
  else
    signtool="$(find "/c/Program Files (x86)/Windows Kits/10/bin" -name signtool.exe 2>/dev/null | sort | tail -1 || true)"
  fi
  if [ -n "${SETHU_WINDOWS_PFX:-}" ] && [ -f "${SETHU_WINDOWS_PFX:-}" ] && [ -n "$signtool" ]; then
    echo "==> Authenticode signing $(basename "$file")"
    "$signtool" sign /f "$SETHU_WINDOWS_PFX" /p "${SETHU_WINDOWS_PFX_PASSWORD:-}" \
      /tr "http://timestamp.digicert.com" /td sha256 /fd sha256 "$file"
  else
    echo "    Authenticode signing skipped (no SETHU_WINDOWS_PFX / signtool on this host)."
  fi
}
sign_windows_artifact "$ARTIFACT"

# Per-user MSI via wixl (msitools). Available on macOS/Linux via brew/apt and in
# the Linux packaging job; on Windows the Inno Setup Setup EXE is built instead.
WIXL="${WIXL:-$(command -v wixl 2>/dev/null || true)}"
if [ -z "$WIXL" ] && [ -x /opt/homebrew/bin/wixl ]; then WIXL=/opt/homebrew/bin/wixl; fi
if [ -n "$WIXL" ] && [ -x "$WIXL" ]; then
  MSI_ARTIFACT="$REPO/dist/Sethu-Setup-${VERSION}-win-x64.msi"
  echo "==> Building Windows MSI installer $MSI_ARTIFACT"
  "$WIXL" -a x64 -D Version="$VERSION" -D Build="$BUILD" \
    -D SourceDir="$ROOT/dist/win-x64" \
    -o "$MSI_ARTIFACT" "$ROOT/installer/sethu.wxs"
  sign_windows_artifact "$MSI_ARTIFACT"
else
  echo "    wixl not found; skipping MSI (Inno Setup Setup EXE is built on the Windows runner)."
fi

# Inno Setup Setup EXE (built on the Windows CI runner where ISCC is installed).
ISCC="${ISCC:-}"
if [ -z "$ISCC" ] && command -v ISCC.exe >/dev/null 2>&1; then ISCC="$(command -v ISCC.exe)"; fi
if [ -z "$ISCC" ] && command -v iscc >/dev/null 2>&1; then ISCC="$(command -v iscc)"; fi
if [ -z "$ISCC" ] && [ -x "C:/Program Files (x86)/Inno Setup 6/ISCC.exe" ]; then
  ISCC="C:/Program Files (x86)/Inno Setup 6/ISCC.exe"
fi
if [ -n "$ISCC" ] && [ -x "$ISCC" ]; then
  SETUP_ARTIFACT="$REPO/dist/Sethu-Setup-${VERSION}-win-x64.exe"
  echo "==> Building Inno Setup installer $SETUP_ARTIFACT"
  "$ISCC" "/DMyAppVersion=$VERSION" "/DMyAppBuild=$BUILD" "$ROOT/installer/sethu.iss"
  sign_windows_artifact "$SETUP_ARTIFACT"
fi

echo "==> Writing Windows checksums"
(
  cd "$REPO/dist"
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "Sethu-${VERSION}-win-x64-preview.exe" > "SHA256SUMS-windows-preview.txt"
    if [ -f "Sethu-Setup-${VERSION}-win-x64.msi" ]; then sha256sum "Sethu-Setup-${VERSION}-win-x64.msi" >> "SHA256SUMS-windows-preview.txt"; fi
    if [ -f "Sethu-Setup-${VERSION}-win-x64.exe" ]; then sha256sum "Sethu-Setup-${VERSION}-win-x64.exe" >> "SHA256SUMS-windows-preview.txt"; fi
  else
    shasum -a 256 "Sethu-${VERSION}-win-x64-preview.exe" > "SHA256SUMS-windows-preview.txt"
    if [ -f "Sethu-Setup-${VERSION}-win-x64.msi" ]; then shasum -a 256 "Sethu-Setup-${VERSION}-win-x64.msi" >> "SHA256SUMS-windows-preview.txt"; fi
    if [ -f "Sethu-Setup-${VERSION}-win-x64.exe" ]; then shasum -a 256 "Sethu-Setup-${VERSION}-win-x64.exe" >> "SHA256SUMS-windows-preview.txt"; fi
  fi
)
ls -lh "$ARTIFACT" "$REPO/dist/Sethu-Setup-${VERSION}-win-x64.msi" 2>/dev/null || true
cat "$REPO/dist/SHA256SUMS-windows-preview.txt"
