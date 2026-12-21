#!/usr/bin/env bash
# Release build with store compliance verification.
set -euo pipefail

cd "$(dirname "$0")/.."
# shellcheck disable=SC1091
source "$(cd "$(dirname "$0")/../.." && pwd)/tool/load_env.sh"

API_URL="${API_BASE_URL:-https://citizen-api.mywaitime.com}"
NEWS_KEY="${NEWS_API_KEY:-}"
DART_DEFINES=(--dart-define=API_BASE_URL="$API_URL")
if [ -n "$NEWS_KEY" ]; then
  DART_DEFINES+=(--dart-define=NEWS_API_KEY="$NEWS_KEY")
fi

echo "Running store compliance check..."
bash tool/verify_store_compliance.sh

echo "Cleaning build outputs (drops stale assets from earlier builds)..."
flutter clean
flutter pub get

echo "Building Android App Bundle..."
bash ../tool/update_public_feed.sh || true
flutter build appbundle --release "${DART_DEFINES[@]}"

echo "Building iOS IPA..."
flutter build ipa --release \
  --export-options-plist=ios/ExportOptionsAppStore.plist \
  "${DART_DEFINES[@]}"

VERSION="$(rg -n '^version:' pubspec.yaml | head -1 | sed -E 's/.*version:[[:space:]]*([0-9]+\.[0-9]+\.[0-9]+)\+.*/\1/')"
AAB_SRC="build/app/outputs/bundle/release/app-release.aab"
IPA_SRC="$(ls build/ios/ipa/*.ipa | head -1)"
mkdir -p releases

echo "Verifying Android signing (must not be Android Debug)..."
SIGNER_OUT="$(jarsigner -verify -verbose -certs "$AAB_SRC" 2>&1 || true)"
echo "$SIGNER_OUT" | rg -i "Signer|CN=" | head -20 || true
if echo "$SIGNER_OUT" | rg -qi "Android Debug"; then
  echo "ERROR: AAB is debug-signed — refusing release copy." >&2
  exit 1
fi

echo "Verifying iOS distribution signing..."
TMP_IPA="/tmp/lnb_ipa_check_$$"
rm -rf "$TMP_IPA"
mkdir -p "$TMP_IPA"
unzip -q -o "$IPA_SRC" -d "$TMP_IPA"
AUTH="$(codesign -dvv "$TMP_IPA/Payload/Runner.app" 2>&1 | rg "Authority=" || true)"
echo "$AUTH"
if ! echo "$AUTH" | rg -q "Apple Distribution"; then
  echo "ERROR: IPA is not Apple Distribution signed — refusing release copy." >&2
  exit 1
fi

AAB_OUT="releases/localnewsbreaker-${VERSION}-release.aab"
IPA_OUT="releases/localnewsbreaker-${VERSION}-appstore.ipa"
cp "$AAB_SRC" "$AAB_OUT"
cp "$IPA_SRC" "$IPA_OUT"

echo "Done."
echo "  AAB: $AAB_OUT"
echo "  IPA: $IPA_OUT"
