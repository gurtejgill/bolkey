#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IOS_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
FRAMEWORKS_DIR="$IOS_DIR/Frameworks"

SHERPA_VERSION="1.12.34"
ARCHIVE="sherpa-onnx-v${SHERPA_VERSION}-ios-no-tts.tar.bz2"
URL="https://github.com/k2-fsa/sherpa-onnx/releases/download/v${SHERPA_VERSION}/${ARCHIVE}"

if [[ -d "$FRAMEWORKS_DIR/sherpa-onnx.xcframework" ]]; then
  echo "sherpa-onnx.xcframework already present in $FRAMEWORKS_DIR"
  exit 0
fi

mkdir -p "$FRAMEWORKS_DIR"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

echo "Downloading $URL ..."
curl -fSL "$URL" -o "$TMP_DIR/$ARCHIVE"

echo "Extracting sherpa-onnx iOS frameworks..."
tar -xjf "$TMP_DIR/$ARCHIVE" -C "$TMP_DIR"

# Copy every xcframework found inside the release archive into ios/Frameworks/
find "$TMP_DIR" -maxdepth 4 -name "*.xcframework" -print0 | while IFS= read -r -d '' fw; do
  base="$(basename "$fw")"
  rm -rf "$FRAMEWORKS_DIR/$base"
  cp -R "$fw" "$FRAMEWORKS_DIR/$base"
  echo "Installed $base"
done

# Ensure c-api.h is accessible at a stable path for the bridging header
if [[ ! -f "$FRAMEWORKS_DIR/sherpa-onnx.xcframework/ios-arm64/Headers/sherpa-onnx/c-api/c-api.h" ]]; then
  echo "Checking header layout inside sherpa-onnx.xcframework..."
  find "$FRAMEWORKS_DIR/sherpa-onnx.xcframework" -name "c-api.h"
fi

echo "Done! Next run: xcodegen generate"
