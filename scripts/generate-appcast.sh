#!/usr/bin/env bash
set -euo pipefail

# Generates a Sparkle EdDSA-signed appcast.xml for a packaged GSMS .dmg.
# Usage: scripts/generate-appcast.sh <dmg-path> <output-appcast-path> <release-tag> [release-notes-md]
#
# Uses SPARKLE_PRIVATE_KEY (base64 Ed25519 seed) via stdin when set, or falls back
# to the macOS login Keychain account ($SPARKLE_KEYCHAIN_ACCOUNT, default: ed25519).

if [[ $# -lt 3 || $# -gt 4 ]]; then
    echo "Usage: $0 <dmg-path> <output-appcast-path> <release-tag> [release-notes-md]" >&2
    exit 1
fi

DMG_PATH="$1"
OUTPUT_APPCAST="$2"
RELEASE_TAG="$3"
RELEASE_NOTES_PATH="${4:-}"

if [[ ! -f "$DMG_PATH" ]]; then
    echo "Error: DMG not found at: $DMG_PATH" >&2
    exit 1
fi

REPO_SLUG="${GITHUB_REPOSITORY:-drewdev02/gsms}"
GENERATE_APPCAST="${SPARKLE_GENERATE_APPCAST:-}"
if [[ -z "$GENERATE_APPCAST" ]]; then
    GENERATE_APPCAST="$(find build/spm -type f -name generate_appcast 2>/dev/null | head -n 1 || true)"
fi
if [[ -z "$GENERATE_APPCAST" || ! -x "$GENERATE_APPCAST" ]]; then
    echo "Error: Sparkle generate_appcast binary not found under build/spm. Resolve packages first or set SPARKLE_GENERATE_APPCAST." >&2
    exit 1
fi

mkdir -p "$(dirname "$OUTPUT_APPCAST")"
OUTPUT_DIR="$(cd "$(dirname "$OUTPUT_APPCAST")" && pwd)"
FINAL_APPCAST="$OUTPUT_DIR/$(basename "$OUTPUT_APPCAST")"

STAGING_DIR="$(mktemp -d "${TMPDIR:-/tmp}/gsms-appcast.XXXXXX")"
cleanup() {
    rm -rf "$STAGING_DIR"
}
trap cleanup EXIT

DMG_NAME="$(basename "$DMG_PATH")"
DMG_STEM="${DMG_NAME%.dmg}"
cp "$DMG_PATH" "$STAGING_DIR/$DMG_NAME"

if [[ -n "$RELEASE_NOTES_PATH" && -s "$RELEASE_NOTES_PATH" ]]; then
    cp "$RELEASE_NOTES_PATH" "$STAGING_DIR/${DMG_STEM}.md"
fi

APPCAST_ARGS=(
    --download-url-prefix "https://github.com/${REPO_SLUG}/releases/download/${RELEASE_TAG}/"
    --link "https://github.com/${REPO_SLUG}"
    --full-release-notes-url "https://github.com/${REPO_SLUG}/releases/tag/${RELEASE_TAG}"
    --embed-release-notes
    -o "$FINAL_APPCAST"
)

if [[ -n "${SPARKLE_PRIVATE_KEY:-}" ]]; then
    printf '%s\n' "$SPARKLE_PRIVATE_KEY" | "$GENERATE_APPCAST" --ed-key-file - "${APPCAST_ARGS[@]}" "$STAGING_DIR"
else
    KEYCHAIN_ACCOUNT="${SPARKLE_KEYCHAIN_ACCOUNT:-ed25519}"
    "$GENERATE_APPCAST" --account "$KEYCHAIN_ACCOUNT" "${APPCAST_ARGS[@]}" "$STAGING_DIR"
fi

echo "Created: $FINAL_APPCAST"
