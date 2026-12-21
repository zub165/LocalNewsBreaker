# GoDaddy `:8004` — add user settings API

Deploy these changes to your **combined-api** on GoDaddy (`208.109.215.53:8004`).  
The Flutter app **Settings** tab calls:

| Method | Path | Auth |
|--------|------|------|
| GET | `/api/v1/users/me/settings/` | Bearer JWT |
| PATCH | `/api/v1/users/me/settings/` | Bearer JWT |

**Status today:** returns **404** on production — add after deploy.

---

## 1. Copy files from this repo

| File | Purpose |
|------|---------|
| `api/models.py` → `UserSettings` model | PostgreSQL table |
| `api/settings_views.py` | GET/PATCH handler |
| `api/jwt_utils.py` | Read user from JWT (must match your login token secret/algorithm) |
| `api/urls.py` | Route `v1/users/me/settings/` |

---

## 2. SSH to GoDaddy VPS

```bash
cd /path/to/combined-api   # e.g. citizen_news_backend
source venv/bin/activate
pip install PyJWT>=2.8.0
python manage.py makemigrations api
python manage.py migrate
pm2 restart citizen-news-api   # or your PM2 name on port 8004
```

---

## 3. Wire URL (if not using repo `api/urls.py` directly)

In your v1 urlpatterns:

```python
path("users/me/settings/", settings_views.user_settings),
```

Full path: `/api/v1/users/me/settings/`

---

## 4. JWT note

`api/jwt_utils.py` decodes with `settings.SECRET_KEY` and algorithm **HS256**.  
If GoDaddy uses **SimpleJWT** with a different signing key, change `jwt_utils.py` to use the same config as `/api/v1/auth/login/`.

---

## 5. Test after deploy

```bash
# Without token → 401
curl -s -o /dev/null -w "%{http_code}\n" \
  http://208.109.215.53:8004/api/v1/users/me/settings/

# With token (replace TOKEN)
curl -s http://208.109.215.53:8004/api/v1/users/me/settings/ \
  -H "Authorization: Bearer TOKEN"

curl -s -X PATCH http://208.109.215.53:8004/api/v1/users/me/settings/ \
  -H "Authorization: Bearer TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"dark_mode":true,"notifications_enabled":true,"default_category":"local","language":"en"}'
```

Expected GET/PATCH response:

```json
{
  "dark_mode": true,
  "notifications_enabled": true,
  "default_category": "local",
  "language": "en",
  "updated_at": "2026-07-04T12:00:00+00:00"
}
```

---

## 6. Optional hardening (recommended)

- Require JWT on `/api/v1/projects/*` (currently open without auth)
- Add **HTTPS** via Nginx + Let's Encrypt in front of `:8004`
- Use the same PostgreSQL DB as auth users so `UserSettings.user` FK works

---

## 7. Flutter app behavior

- Settings saved **locally first** (Hive `settings` box)
- When user is **signed in**, app syncs via GET on open and PATCH on change
- If endpoint returns **404**, app keeps local-only settings (no crash)

App version with Settings tab: **1.0.11+14**
