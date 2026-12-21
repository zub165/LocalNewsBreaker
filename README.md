# LocalNewsBreaker

A community-powered news platform that uses AI to verify and curate local news stories.

## Features

- 📝 Submit local news stories with media attachments
- 🤖 AI-powered story summarization and truth verification
- 📊 Truth Index scoring system
- 📰 Daily PDF newspaper generation
- 🔍 Advanced search and filtering
- 📱 Mobile-responsive interface

## Setup

### Production backend (what the apps actually call)

- **Live API:** `https://citizen-api.mywaitime.com/api/v1/` → nginx → `combined_backend` (Gunicorn, port **8004**) on the GoDaddy VPS.
- **Source of truth:** [`server/citizen_news/`](server/citizen_news/) is the deployed Django app. Edit it here, then `rsync` to `/home/newgen/combined-backend/citizen_news/`, run `python manage.py migrate citizen_news`, and `sudo systemctl restart combined_backend`.
- Reporter media is served by nginx from `/var/www/citizen-media/story_media/` at `/media/story_media/`.
- Newsroom endpoints: `v1/newsroom/languages/`, `v1/translate/`, `v1/assist/`, `v1/media/upload/`, `v1/media/transcribe/` (AI via Groq, Ollama fallback).
- Smoke test: `bash tool/test_all_endpoints.sh` (uses the app-review reporter and editor accounts).

> **Legacy:** the top-level `api/` + `dj_backend/` + `manage.py` below are an older local stub (port 8001). They are **not deployed** and lack the newsroom, permissions and media features — use them only for offline experiments.

### Django API on port 8001 (legacy local stub)

**One** Django process on **port 8001** (e.g. `citizen_news_backend` / `citizen-news-api` in PM2) serves **multiple Flutter clients** from the same base URL. This repo’s **Local News Breaker** app calls the **news** routes; **BuildSmart Pro** (planner / copilot) uses the same host and port but different paths (e.g. config and copilot-plan). You do **not** run a separate backend per Flutter app on 8001—only **different URL paths** under `/api/` or `/api/v1/`.

Other services (**AI Schedule** on **8011**, **Hospital Finder** on **3015**, etc.) are **not** this shared API unless a client is explicitly configured to point there.

Runs on **port 8001** and exposes JSON APIs under `/api/` (and versioned aliases under `/api/v1/` when enabled).

```bash
python -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt

# Configure .env:
# OPENAI_API_KEY=...
# SUPABASE_URL=...
# SUPABASE_KEY=...
# DJANGO_SECRET_KEY=...
# DJANGO_ALLOWED_HOSTS=yourdomain.com,www.yourdomain.com
# DJANGO_CORS_ALLOWED_ORIGINS=https://your-frontend-domain.com

python manage.py runserver 0.0.0.0:8001
```

Endpoints:
- `GET /api/health`
- `POST /api/submit`
- `GET /api/news`
- `GET /api/search?q=...`
- `GET /api/generate-pdf`

### Flutter mobile app (Local News Breaker)

Use the **same** `API_BASE_URL` as any other client hitting this stack (e.g. BuildSmart Pro) if they talk to the **same** server—typically `https://your-domain` or `http://HOST:8001` in development. It is the **shared** Django API (Citizen News / citizen_news_backend), not a port dedicated only to this app. Point `API_BASE_URL` at your host (VPS / reverse proxy), not `127.0.0.1`, on real devices.

**Local News Breaker** uses the news-related endpoints (prefer **`/api/v1/...`** when your server exposes them). Example paths (see the backend `README.md` for the full table):

- `GET /api/health`, `GET /api/status`
- `POST /api/submit` — JSON: `title`, `body`, optional `media_urls`, `location`, `language`, `source`
- `GET /api/news` — published by default; `?status=pending&limit=&offset=`
- `GET /api/search?q=...`
- `GET /api/generate-pdf`
- `GET /api/stories/<id>`

**AI Schedule** (separate service) should use port **8011** and its own `/health/`, `/api/ml/`, etc., not 8001.

Set backend URL at build time:

```bash
cd mobile
flutter run --dart-define=API_BASE_URL=http://YOUR_HOST:8001
```

### React web app (GitHub Pages)

Browser client in `web/` — Vite + React, built into `website/app/`.

```bash
cd web
npm install
npm run dev          # http://localhost:5180 (proxies /api → backend)
npm run build        # output → website/app/
```

Live (after deploy): **https://zub165.github.io/LocalNewsBreaker/app/**

See [web/README.md](web/README.md) for HTTPS/CORS notes when calling the VPS API from GitHub Pages.

1. Clone the repository:
```bash
git clone https://github.com/yourusername/LocalNewsBreaker.git
cd LocalNewsBreaker
```

2. Create a virtual environment and activate it:
```bash
python -m venv venv
source venv/bin/activate  # On Windows: venv\Scripts\activate
```

3. Install dependencies:
```bash
pip install -r requirements.txt
```

4. Create a `.env` file with your API keys:
```
OPENAI_API_KEY=your_openai_api_key
SUPABASE_URL=your_supabase_url
SUPABASE_KEY=your_supabase_key
```

5. Set up Supabase:
   - Create a new project in Supabase
   - Create a `news` table with the following schema:
     ```sql
     create table news (
       id uuid default uuid_generate_v4() primary key,
       title text not null,
       description text not null,
       location text,
       media text[],
       user_id text,
       summary text,
       truth_index integer,
       timestamp timestamptz default now()
     );
     ```
   - Create storage buckets for `media` and `pdfs`

6. Run the application:
```bash
python backend.py
```

## API Endpoints

- `POST /api/submit` - Submit a new news story
- `GET /api/news` - Get news stories with optional filters
- `GET /api/generate-pdf` - Generate daily PDF newspaper
- `GET /api/search` - Search news stories

## Contributing

1. Fork the repository
2. Create a feature branch
3. Commit your changes
4. Push to the branch
5. Create a Pull Request

## License

This project is licensed under the MIT License - see the LICENSE file for details. 