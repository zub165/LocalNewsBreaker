#!/usr/bin/env bash
# Store compliance check — run before release AAB/IPA builds.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
MOBILE="$(cd "$(dirname "$0")/.." && pwd)"
WEB="$ROOT/website"
MAIN_DART="$MOBILE/lib/main.dart"
CONTACT_EMAIL="zub165@yahoo.com"
FAIL=0

err() { echo "FAIL: $1"; FAIL=1; }
ok()  { echo "OK:   $1"; }

echo "=== LocalNewsBreaker store compliance ==="

# Website pages
for f in support.html privacy.html delete-account.html; do
  if [[ -f "$WEB/$f" ]]; then
    ok "website/$f exists"
  else
    err "Missing website/$f"
  fi
done

if [[ -f "$WEB/delete-account.html" ]]; then
  grep -q "Delete Account" "$WEB/delete-account.html" || err "delete-account.html must describe in-app Delete Account"
  grep -q "$CONTACT_EMAIL" "$WEB/delete-account.html" || err "delete-account.html must include $CONTACT_EMAIL"
fi

if [[ -f "$WEB/privacy.html" ]]; then
  grep -qi "privacy" "$WEB/privacy.html" || err "privacy.html must contain privacy policy content"
fi

# In-app delete account
if [[ -f "$MAIN_DART" ]]; then
  grep -q "Delete Account" "$MAIN_DART" || err "main.dart missing Delete Account UI"
  grep -q "deleteAccount" "$MAIN_DART" || err "main.dart missing deleteAccount() call"
  grep -q "users/me" "$MAIN_DART" || err "main.dart missing DELETE /api/v1/users/me/ API"
  grep -q "kContactEmail" "$MAIN_DART" || err "main.dart missing in-app contact email"
  grep -q "ContactPage" "$MAIN_DART" || err "main.dart missing ContactPage"
  grep -q "_storyPublisher" "$MAIN_DART" || err "main.dart missing publisher attribution"
  grep -q "_filterNewsPolicyStories" "$MAIN_DART" || err "main.dart missing fresh-news filter for Play News policy"
else
  err "Missing $MAIN_DART"
fi

if [[ -f "$WEB/support.html" ]]; then
  grep -q "$CONTACT_EMAIL" "$WEB/support.html" || err "support.html must include $CONTACT_EMAIL"
fi

echo "========================================"
if [[ $FAIL -ne 0 ]]; then
  echo "Store compliance FAILED. Fix issues before release build."
  exit 1
fi
echo "Store compliance PASSED."
exit 0
