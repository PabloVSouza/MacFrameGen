#!/bin/zsh
# Fetches Syphon-Framework (BSD licence) at a pinned commit and builds Syphon.framework into
# build/Syphon, where build.sh picks it up for the "Send to OBS via Syphon" output.
# Needs Xcode (not only the Command Line Tools) and its Metal Toolchain. Run it once; it does nothing
# when the pinned revision is already built.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT=$PWD

REPO="https://github.com/Syphon/Syphon-Framework.git"
REV="f4761677a45b8034a3c2069ec0f3d2553da81fba"   # main, 2026-09-21
SRC="$ROOT/build/syphon-src"
SYM="$ROOT/build/syphon-build"
OUT="${SYPHON_DIR:-$ROOT/build/Syphon}"
STAMP="$OUT/.rev"   # line 1: revision, line 2: the Xcode it was built with
XCODE="$(xcodebuild -version 2>/dev/null | paste -sd ' ' - || true)"

if [[ -f $STAMP && "$(sed -n 1p "$STAMP")" == "$REV" && -e $OUT/Syphon.framework/Syphon ]]; then
  echo "OK  $OUT/Syphon.framework (already built with $(sed -n 2p "$STAMP"))"
  exit 0
fi

if [[ ! -d $SRC/.git ]]; then
  rm -rf "$SRC"
  git clone -q "$REPO" "$SRC"
fi
git -C "$SRC" cat-file -e "$REV^{commit}" 2>/dev/null || git -C "$SRC" fetch -q origin
git -C "$SRC" checkout -q --detach "$REV"
if [[ "$(git -C "$SRC" rev-parse HEAD)" != "$REV" || -n "$(git -C "$SRC" status --porcelain --untracked-files=no)" ]]; then
  echo "$SRC is not a clean checkout of $REV. Delete it to fetch a fresh copy." >&2
  exit 1
fi

rm -rf "$SYM"
LOG="$ROOT/build/syphon-build.log"
if ! xcodebuild -project "$SRC/Syphon.xcodeproj" -target Syphon -configuration Release \
     ARCHS=arm64 ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=NO SYMROOT="$SYM" build >"$LOG" 2>&1; then
  grep -E 'error:' "$LOG" | sort -u | head -5 >&2 || true
  echo "Syphon build failed ($LOG). Without the Metal Toolchain: xcodebuild -downloadComponent MetalToolchain" >&2
  exit 1
fi

rm -rf "$OUT"
mkdir -p "$OUT"
ditto "$SYM/Release/Syphon.framework" "$OUT/Syphon.framework"
cp "$SRC/License.txt" "$OUT/Syphon-License.txt"
printf '%s\n%s\n' "$REV" "$XCODE" >"$STAMP"
echo "OK  $OUT/Syphon.framework ($REV, $XCODE)"
