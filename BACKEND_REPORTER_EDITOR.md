# Backend: Reporter & Editor Roles (GoDaddy `:8004`)

The mobile app **v1.0.12+** adds Reporter and Editor workflows. Deploy the following on the production API at `http://208.109.215.53:8004`.

## Feature comparison (web vs app)

| Feature | Manufactured Script Detector (index.html) | LocalNewsBreaker app |
|---------|-------------------------------------------|----------------------|
| Paste text & analyze narrative | Yes (local JS) | Yes — **Insights → Analyze Narrative** |
| Truth / risk gauge | Yes | Yes — risk score + evidence flags (local) |
| URL / RSS / NewsAPI fetch | Yes | **Yes** — Insights → **URL** tab (allorigins, rss2json, NewsAPI) |
| Submit citizen stories | No | Yes — **Report** tab |
| My submissions | No | Yes — **Report → My Stories** |
| Editor review queue | No | Yes — **Report → Review** (editors only) |
| Published feed + PDF | No | Yes |

---

## Required API changes

### 1. User profile must include `role`

**Endpoint:** `GET /api/v1/users/me/`  
**Auth:** Bearer JWT

**Response must include one of:**

```json
{
  "id": 1,
  "username": "jane",
  "email": "jane@example.com",
  "role": "reporter"
}
```

**Allowed values:** `"reporter"` (default), `"editor"`, `"admin"`

**Fallback (app also accepts):** `"is_staff": true` → treated as editor.

**Also return `role` in login/register response** under `user`:

```json
{
  "access": "...",
  "refresh": "...",
  "user": { "id": 1, "username": "jane", "role": "editor" }
}
```

**Django example (User model or profile):**

```python
class UserProfile(models.Model):
    user = models.OneToOneField(User, on_delete=models.CASCADE)
    role = models.CharField(max_length=20, default='reporter',
        choices=[('reporter', 'Reporter'), ('editor', 'Editor'), ('admin', 'Admin')])
```

---

### 2. Pending queue — editor-only

**Endpoint:** `GET /api/v1/news/?status=pending`  
**Auth:** Required; **403 if not editor/admin**

Returns stories with `status=pending` submitted by reporters.

**Already works on `:8004` for testing** — add server-side role check before returning data.

---

### 3. Approve / reject — editor-only

**Endpoint:** `POST /api/v1/approve/`  
**Auth:** Required; **403 if not editor/admin**

**Body:**

```json
{ "id": 42, "status": "published" }
```

or

```json
{ "id": 42, "status": "rejected" }
```

**Response:** `200` with updated story object.

**Django example:**

```python
@api_view(['POST'])
@permission_classes([IsAuthenticated])
def approve_story(request):
    if request.user.profile.role not in ('editor', 'admin') and not request.user.is_staff:
        return Response({'detail': 'Editor access required'}, status=403)
    story = get_object_or_404(Story, pk=request.data.get('id'))
    story.status = request.data.get('status', 'published')
    story.save()
    return Response(StorySerializer(story).data)
```

---

### 4. Reporter submissions (already used)

| Method | Path | Auth | Purpose |
|--------|------|------|---------|
| POST | `/api/v1/submit/` | JWT recommended | Create story (`status=pending`) |
| GET | `/api/v1/news/my/` | JWT required | List current user's submissions |

Submit body (app sends):

```json
{
  "title": "...",
  "body": "...",
  "category": "local",
  "location": "...",
  "media_urls": [],
  "language": "en",
  "source": "citizen_app"
}
```

---

## Optional endpoints

### 5. Server-side narrative analysis

**POST `/api/v1/analyze/`** — not required today; app runs local heuristics (same as index.html `analyzeLocal()`).

If added later:

```json
{ "text": "article body..." }
```

Response:

```json
{
  "risk_score": 0.42,
  "is_manufactured": true,
  "evidence": ["Emotional: shocking", "Vague attribution"]
}
```

### 6. Admin role assignment

**PATCH `/api/v1/users/{id}/role/`** — admin only, body `{ "role": "editor" }`.

Or assign via Django admin on UserProfile.

### 7. User settings (Settings tab)

Deploy from repo:

- `GET /api/v1/users/me/settings/`
- `PATCH /api/v1/users/me/settings/`

See `GODADDY_SETTINGS_API.md`. Currently **404** on production.

---

## Assigning roles on GoDaddy

1. SSH to server, open Django shell: `python manage.py shell`
2. Example:

```python
from django.contrib.auth.models import User
u = User.objects.get(username='editor1')
u.is_staff = True  # app treats as editor
u.save()
# OR if using profile.role:
# u.profile.role = 'editor'
# u.profile.save()
```

3. User signs out and back in (or app calls `GET /users/me/`) to refresh role.

---

## App behavior summary

| Role | Report tab |
|------|------------|
| Guest | Submit (no tracking) |
| Reporter | Submit + My Stories |
| Editor / Admin | Submit + My Stories + **Review** (publish/reject pending) |

---

## Verification checklist

```bash
# Health
curl -s http://208.109.215.53:8004/api/v1/health/

# Login
TOKEN=$(curl -s -X POST http://208.109.215.53:8004/api/v1/auth/login/ \
  -H 'Content-Type: application/json' \
  -d '{"username":"USER","password":"PASS"}' | jq -r .access)

# Profile role
curl -s http://208.109.215.53:8004/api/v1/users/me/ -H "Authorization: Bearer $TOKEN"

# Pending (editor token)
curl -s "http://208.109.215.53:8004/api/v1/news/?status=pending" -H "Authorization: Bearer $TOKEN"

# Approve
curl -s -X POST http://208.109.215.53:8004/api/v1/approve/ \
  -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
  -d '{"id":1,"status":"published"}'
```
