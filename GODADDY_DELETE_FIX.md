# GoDaddy `:8004` — fix story delete / reject

Production **combined-api** currently ignores `POST /api/v1/approve/` with `"status":"rejected"` (story stays `published`). Mobile v1.0.39+ hides removed stories locally until this is deployed.

## Deploy (VPS)

Copy updated handlers from this repo:

- `api/views.py` — `story_detail` (GET / PATCH / DELETE) + stricter `approve_story`
- `api/urls.py` — `v1/stories/<id>/` → `story_detail`

```bash
# On VPS after copying files
cd /path/to/combined-api
pm2 restart citizen-news-api   # or your PM2 name on port 8004
```

## Verify

```bash
# Reject via PATCH
curl -s -X PATCH http://208.109.215.53:8004/api/v1/stories/45/ \
  -H "Content-Type: application/json" \
  -d '{"status":"rejected"}'

# Or delete permanently
curl -s -X DELETE http://208.109.215.53:8004/api/v1/stories/45/

# Confirm status
curl -s http://208.109.215.53:8004/api/v1/stories/45/
```

Expected: PATCH returns `"status":"rejected"` or DELETE returns 200 and GET returns 404.

## Mobile / Web

- **Mobile** release builds use `http://208.109.215.53:8004` (`mobile/tool/build_release.sh`).
- **Web** uses `VITE_API_BASE_URL` default `http://208.109.215.53:8004` (`web/src/api/client.ts`).
- Settings → Connection shows API URL + health ping for all tabs.
