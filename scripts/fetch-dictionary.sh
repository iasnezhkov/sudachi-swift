#!/usr/bin/env bash
# Download a Sudachi system dictionary + place the auxiliary files
# (char.def, unk.def, rewrite.def) the runtime needs.
#
# Output layout (in $ROOT/dictionaries/):
#   system_<edition>.dic   (40-700 MB depending on edition)
#   char.def
#   unk.def
#   rewrite.def
#   LEGAL, LICENSE-2.0.txt (SudachiDict attribution — keep these next to the
#                           .dic; they must accompany any redistribution)
#
# Usage:
#   scripts/fetch-dictionary.sh                    # core (default)
#   scripts/fetch-dictionary.sh small              # small (~40 MB)
#   scripts/fetch-dictionary.sh full               # full (~700 MB)
#   scripts/fetch-dictionary.sh core 20261015      # pin a specific version
# Env:
#   SUDACHI_DICT_FORMAT — binary dictionary format, v1 (default) or v0

set -euo pipefail

EDITION="${1:-core}"
VERSION="${2:-latest}"

# Which binary format we need is dictated by the pinned sudachi.rs revision in
# crates/sudachi-swift-uniffi/Cargo.toml, not by the caller: sudachi.rs 0.7
# reads only "v1" and rejects v0 outright ("Invalid description: V0 version"),
# while 0.6.x reads only v0. Keep this in step with the pin. v1 builds sit
# under an extra /v1/ path segment on the same CDN, which the SudachiDict README
# documents as the primary download (v0 is legacy).
FORMAT="${SUDACHI_DICT_FORMAT:-v1}"
case "$FORMAT" in
  v1) FORMAT_PATH="v1/" ;;
  v0) FORMAT_PATH="" ;;
  *)
    echo "error: SUDACHI_DICT_FORMAT must be v0 or v1 (got: $FORMAT)" >&2
    exit 1
    ;;
esac

case "$EDITION" in
  small|core|full) ;;
  *)
    echo "error: edition must be one of: small, core, full (got: $EDITION)" >&2
    exit 1
    ;;
esac

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DICT_DIR="$ROOT/dictionaries"
mkdir -p "$DICT_DIR"

# The CDN serves a "latest" alias as a 301 redirect to the current dated
# release, so the no-argument default always resolves.
DICT_NAME="sudachi-dictionary-${VERSION}-${EDITION}"
URL="https://d2ej7fkh96fzlu.cloudfront.net/sudachidict/${FORMAT_PATH}${DICT_NAME}.zip"
TARGET_DIC="$DICT_DIR/system_${EDITION}.dic"

# A v1 dictionary starts with the ASCII magic "SudachiBinaryDic"; a v0 one
# starts with a binary version word. An existing .dic in the other format is
# useless to the pinned engine and would only surface as a confusing load
# error, so treat it as absent and re-fetch.
dic_format() {
  if [ "$(head -c 16 "$1" 2>/dev/null)" = "SudachiBinaryDic" ]; then
    echo "v1"
  else
    echo "v0"
  fi
}

# Extract the 8-digit release date (YYYYMMDD) embedded in the dictionary header.
# Reads the full 256-byte prefix without closing early so pipefail never trips
# on SIGPIPE.
dic_version() {
  head -c 256 "$1" 2>/dev/null \
    | LC_ALL=C tr -c '0-9' '\n' \
    | awk '/^20[0-9]{6}$/ { if (!seen) { print; seen=1 } }'
}

FETCH=1
if [ -f "$TARGET_DIC" ]; then
  EXISTING_FORMAT="$(dic_format "$TARGET_DIC")"
  if [ "$EXISTING_FORMAT" != "$FORMAT" ]; then
    # Left in place until the new one is unpacked, so a failed download does
    # not also cost the file we had.
    echo "==> $TARGET_DIC is $EXISTING_FORMAT, need $FORMAT — re-fetching"
  elif [ "$VERSION" != "latest" ]; then
    EXISTING_VERSION="$(dic_version "$TARGET_DIC")"
    if [ "$EXISTING_VERSION" = "$VERSION" ]; then
      FETCH=0
    else
      echo "==> $TARGET_DIC is version ${EXISTING_VERSION:-unknown}, need $VERSION — re-fetching"
    fi
  else
    FETCH=0
  fi
fi

if [ "$FETCH" -eq 0 ]; then
  echo "==> $TARGET_DIC already exists, skipping download"
  echo "    delete it to re-fetch"
else
  # Download and unpack in a private directory, removed on any exit. Anything
  # an interrupted run left in dictionaries/ (a zip, a sudachi-dictionary-*
  # directory) can then neither be mistaken for this download nor make unzip
  # stop to ask about overwriting it.
  WORK_DIR="$(mktemp -d "$DICT_DIR/.fetch.XXXXXX")"
  trap 'rm -rf "$WORK_DIR"' EXIT
  # bash skips the EXIT trap when a signal kills it; exiting runs it.
  trap 'exit 130' INT
  trap 'exit 143' TERM

  echo "==> Downloading $URL"
  ZIP="$WORK_DIR/${DICT_NAME}.zip"
  # -f makes an HTTP error (e.g. a typo'd version -> 404) fail the script
  # instead of saving an error page as a "zip".
  curl -fL -o "$ZIP" "$URL"

  echo "==> Unzipping"
  unzip -q "$ZIP" -d "$WORK_DIR/unzipped"

  # The zip extracts to a dated directory like
  # sudachi-dictionary-20260723/system_<edition>.dic, not the literal
  # ${VERSION} we passed. Find what actually came out.
  SRC_DIC="$(find "$WORK_DIR/unzipped" -type f -name "system_${EDITION}.dic" | head -1)"
  if [ -z "$SRC_DIC" ]; then
    echo "error: system_${EDITION}.dic not found in $URL" >&2
    exit 1
  fi
  ACTUAL_DIR="$(dirname "$SRC_DIC")"
  mv "$SRC_DIC" "$TARGET_DIC"

  # Keep the dictionary's attribution files next to the .dic — SudachiDict's
  # LEGAL notice must accompany the data if you redistribute it (see NOTICE).
  for f in LEGAL LICENSE-2.0.txt; do
    [ -f "$ACTUAL_DIR/$f" ] && mv "$ACTUAL_DIR/$f" "$DICT_DIR/$f"
  done

  echo "==> Cleaning up"
  rm -rf "$WORK_DIR"
  trap - EXIT INT TERM
fi

# char.def, unk.def and rewrite.def live in the sudachi.rs repo (Apache-2.0 with
# the same redistribution license as the dictionary itself). Fetch them directly
# at the commit pinned in crates/sudachi-swift-uniffi/Cargo.toml so no full git
# checkout of sudachi.rs is needed.
#
# rewrite.def joined the list with 0.7: its DefaultInputTextPlugin resolves the
# file through the config PathResolver, so a resource dir without it fails the
# whole dictionary load ("Failed to resolve relative path rewrite.def").
CARGO_MANIFEST="$ROOT/crates/sudachi-swift-uniffi/Cargo.toml"
SUDACHI_RS_REV="$(sed -n 's/.*sudachi\.rs\.git.*rev = "\([0-9a-f]\{40\}\)".*/\1/p' "$CARGO_MANIFEST" | head -n1)"
if ! [[ "$SUDACHI_RS_REV" =~ ^[0-9a-f]{40}$ ]]; then
  echo "error: could not find a 40-character sudachi.rs rev in $CARGO_MANIFEST" >&2
  exit 1
fi

RESOURCES_BASE="${SUDACHI_RS_RAW_BASE:-https://raw.githubusercontent.com/WorksApplications/sudachi.rs/${SUDACHI_RS_REV}/resources}"
RES_TMP="$(mktemp -d "$DICT_DIR/.resources.XXXXXX")"
trap 'rm -rf "$RES_TMP"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# Compare contents, not mtimes: a checkout or download can hand us a file older
# than the copy already sitting in dictionaries/, and the stale copy then
# survives every re-run. That is not hypothetical — it is how an outdated
# char.def (retired NOOOVBOW2 category) kept breaking 0.7 loads after bumping.
for f in char.def unk.def rewrite.def; do
  curl -fsSL -o "$RES_TMP/$f" "${RESOURCES_BASE}/${f}"
  if ! cmp -s "$RES_TMP/$f" "$DICT_DIR/$f"; then
    mv "$RES_TMP/$f" "$DICT_DIR/$f"
    echo "==> Updated $f"
  fi
done
rm -rf "$RES_TMP"
trap - EXIT INT TERM

echo ""
echo "==> Done. Dictionary contents:"
ls -lh "$DICT_DIR/"
echo ""
echo "    Use in Swift:"
echo "      let dict = try SudachiDictionary("
echo "        systemDictionary: URL(fileURLWithPath: \"\$REPO/dictionaries/system_${EDITION}.dic\")"
echo "      )"
