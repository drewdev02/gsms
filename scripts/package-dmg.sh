#!/usr/bin/env bash
set -euo pipefail

# Packages a built GSMS.app bundle into a compressed macOS .dmg and .sha256 checksum.
# Usage: scripts/package-dmg.sh <path-to-GSMS.app> <output-dmg-path>

if [[ $# -ne 2 ]]; then
    echo "Usage: $0 <path-to-GSMS.app> <output-dmg-path>" >&2
    exit 1
fi

APP_PATH="$1"
OUTPUT_DMG="$2"

if [[ ! -d "$APP_PATH" ]]; then
    echo "Error: App bundle not found at: $APP_PATH" >&2
    exit 1
fi

mkdir -p "$(dirname "$OUTPUT_DMG")"
OUTPUT_DIR="$(cd "$(dirname "$OUTPUT_DMG")" && pwd)"
DMG_NAME="$(basename "$OUTPUT_DMG")"
FINAL_DMG="$OUTPUT_DIR/$DMG_NAME"

STAGING_DIR="$(mktemp -d "${TMPDIR:-/tmp}/gsms-dmg.XXXXXX")"
cleanup() {
    rm -rf "$STAGING_DIR"
}
trap cleanup EXIT

ditto "$APP_PATH" "$STAGING_DIR/GSMS.app"
ln -s /Applications "$STAGING_DIR/Applications"

rm -f "$FINAL_DMG" "$FINAL_DMG.sha256"

hdiutil create \
    -volname "GSMS" \
    -srcfolder "$STAGING_DIR" \
    -ov \
    -format UDZO \
    -imagekey zlib-level=9 \
    "$FINAL_DMG"

hdiutil verify "$FINAL_DMG"

(
    cd "$OUTPUT_DIR"
    shasum -a 256 "$DMG_NAME" > "$DMG_NAME.sha256"
)

echo "Created: $FINAL_DMG"
cat "$FINAL_DMG.sha256"
