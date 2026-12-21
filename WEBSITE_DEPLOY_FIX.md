# Fix broken privacy.html on GitHub Pages

## What went wrong

`https://zub165.github.io/LocalNewsBreaker/privacy.html` showed **AI Assistant** because:

1. GitHub Pages was publishing the **wrong folder** (repo root with old content).
2. `privacy.html` was **never deployed** — GitHub returns **404** and serves a custom **404.html** (the AI chat page).
3. The repo is **private** — GitHub Actions cannot re-enable Pages automatically on your plan.

Correct files are now in:
- `main/website/` (source)
- `gh-pages` branch (deployed copy, commit `87081a4`)

---

## Fix (choose one)

### Option A — Make repo public (fastest for GitHub Pages)

1. GitHub → **LocalNewsBreaker** → **Settings** → **General**
2. Scroll to **Danger Zone** → **Change repository visibility** → **Public**
3. **Settings** → **Pages**
4. Source: **Deploy from a branch**
5. Branch: **`gh-pages`** / **`/ (root)`** → **Save**
6. Wait 2–5 minutes, then open:
   - https://zub165.github.io/LocalNewsBreaker/privacy.html

You should see **Privacy Policy — LocalNewsBreaker** (red header, not AI chat).

### Option B — Keep repo private (GitHub Pro required)

Private repos need **GitHub Pro/Team/Enterprise** for Pages. With Pro:

1. **Settings** → **Pages** → **Build and deployment** → **GitHub Actions**
2. Re-run workflow: **Actions** → **Deploy to GitHub Pages** → **Run workflow**

### Option C — Host on GoDaddy (no GitHub Pages)

Serve `website/` from your VPS with Nginx:

```nginx
# /etc/nginx/sites-available/localnewsbreaker-web
server {
    listen 80;
    server_name 208.109.215.53;   # or your domain

    root /var/www/localnewsbreaker;
    index index.html;

    location / {
        try_files $uri $uri/ =404;
    }
}
```

Deploy files:

```bash
scp -r website/* user@208.109.215.53:/var/www/localnewsbreaker/
sudo nginx -t && sudo systemctl reload nginx
```

App Store URLs (after HTTPS on domain):

- `https://yourdomain.com/privacy.html`
- `https://yourdomain.com/support.html`
- `https://yourdomain.com/delete-account.html`

---

## App Store URLs (after fix)

| Field | URL |
|-------|-----|
| Privacy Policy | `https://zub165.github.io/LocalNewsBreaker/privacy.html` |
| User Privacy Choices | `https://zub165.github.io/LocalNewsBreaker/delete-account.html` |
| Support | `https://zub165.github.io/LocalNewsBreaker/support.html` |

**Test before submitting:** page title must be **Privacy Policy — LocalNewsBreaker**, not AI Assistant.
