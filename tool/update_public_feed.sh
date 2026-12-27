#!/usr/bin/env bash
# Refresh public feed.json for GitHub Pages + app offline fallback (Play News policy).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck disable=SC1091
[[ -f "$ROOT/tool/load_env.sh" ]] && source "$ROOT/tool/load_env.sh"
OUT="$ROOT/website/feed.json"
API_BASE="${API_BASE:-https://citizen-api.mywaitime.com}"
CITIZEN_API="${API_BASE}/api/v1/news/?status=published&origin=citizen&limit=40"
WIRE_API="${API_BASE}/api/v1/news/?status=published&origin=wire&limit=80"

fetch_json() {
  curl --fail --show-error --location \
    --retry 5 \
    --retry-delay 10 \
    --retry-all-errors \
    --connect-timeout 30 \
    --max-time 180 \
    "$1"
}

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "Fetching reporter stories from $CITIZEN_API"
fetch_json "$CITIZEN_API" > "$TMP/citizen.json"
echo "Fetching capped wire stories from $WIRE_API"
fetch_json "$WIRE_API" > "$TMP/wire.json"
python3 - <<'PY' "$TMP/citizen.json" "$TMP/wire.json" "$OUT"
import json, sys
from datetime import datetime, timezone, timedelta

citizen_path, wire_path, out = sys.argv[1], sys.argv[2], sys.argv[3]

def stories(path):
    with open(path, encoding="utf-8") as f:
        data = json.load(f)
    return data.get("results") or data.get("stories") or []

def is_wire(s):
    return bool(s.get("is_external")) or str(s.get("source") or "").startswith("rss:")

def publisher_for(s):
    src = s.get("source") or ""
    publisher = s.get("author") or ""
    if not publisher and " - " in (s.get("title") or ""):
        publisher = (s.get("title") or "").split(" - ")[-1].strip()
    if not publisher and src.startswith("rss:"):
        publisher = src.replace("rss:", "").replace("-", " ").title()
    return publisher or "LocalNewsBreaker"

now = datetime.now(timezone.utc)
cutoff = now - timedelta(days=30)
fresh = []
seen = set()
for s in stories(citizen_path):
    if is_wire(s):
        continue
    sid = s.get("id")
    if sid in seen:
        continue
    seen.add(sid)
    fresh.append({**s, "publisher": publisher_for(s)})

wire_counts = {}
for s in stories(wire_path):
    if not is_wire(s):
        continue
    ts = s.get("published_at") or s.get("created_at")
    if not ts:
        continue
    try:
        dt = datetime.fromisoformat(ts.replace("Z", "+00:00"))
    except ValueError:
        continue
    if dt < cutoff:
        continue
    cat = s.get("category") or "world"
    if wire_counts.get(cat, 0) >= 8:
        continue
    sid = s.get("id")
    if sid in seen:
        continue
    seen.add(sid)
    wire_counts[cat] = wire_counts.get(cat, 0) + 1
    fresh.append({**s, "publisher": publisher_for(s)})

fresh.sort(key=lambda x: (1 if is_wire(x) else 0, -(datetime.fromisoformat((x.get("published_at") or x.get("created_at") or "1970-01-01").replace("Z", "+00:00")).timestamp())))
payload = {
    "updated_at": now.isoformat(),
    "count": len(fresh),
    "citizen_count": sum(1 for s in fresh if not is_wire(s)),
    "wire_count": sum(1 for s in fresh if is_wire(s)),
    "stories": fresh,
}
with open(out, "w", encoding="utf-8") as f:
    json.dump(payload, f, indent=2)
print(f"Wrote {len(fresh)} stories ({payload['citizen_count']} reporters, {payload['wire_count']} wire) to {out}")
PY
