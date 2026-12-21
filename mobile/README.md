# Local News Breaker (Flutter)

Native **Local News Breaker** client for crowdsourced local news (feed, submit, search) against the shared Django API.

## Backend: same server as BuildSmart Pro

Port **8001** is **one** shared API process (e.g. `citizen_news_backend` / `citizen-news-api` in PM2). This app and **BuildSmart Pro** use the **same** `API_BASE_URL` when they target the same host; they only differ by **routes** (news vs planner/copilot). HTTP calls in `lib/main.dart` **prefer `/api/v1/...`** (e.g. `/api/v1/news/`) and **fall back to `/api/...`** if the versioned path returns **404** (older servers). **BuildSmart Pro** should use the same pattern for health/copilot until all servers expose v1.

Other stacks (e.g. AI Schedule on **8011**, Hospital Finder on **3015**) are **not** this API unless you point a client there on purpose.

## Configure the API URL

Real devices cannot use `localhost` for your laptop. Set the base URL at build/run time:

```bash
flutter run --dart-define=API_BASE_URL=https://your-domain
# or, for LAN / dev:
flutter run --dart-define=API_BASE_URL=http://YOUR_LAN_IP:8001
```

The default in `lib/main.dart` is only a fallback; prefer `--dart-define` or your CI secrets for production.

## Project layout

- **`lib/main.dart`** — App entry, navigation, HTTP client, screens (see code for exact paths).
- **`pubspec.yaml`** — Dependencies.

For full stack setup, env vars, and endpoint tables, see the repository root **`README.md`** and **`backend_fix_notes.md`**.

## Getting started

```bash
cd mobile
flutter pub get
flutter run --dart-define=API_BASE_URL=https://your-domain
```

Flutter docs: [https://docs.flutter.dev/](https://docs.flutter.dev/)
