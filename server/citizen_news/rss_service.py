"""RSS / Atom fetch and ingest into Story records."""
from __future__ import annotations

import hashlib
import logging
import re
from datetime import datetime as dt, timedelta
from html import unescape

import feedparser
from django.db.models import Q
from django.utils import timezone
from django.utils.dateparse import parse_datetime

from .models import NewsSource, Story
from .services import apply_truth_to_story

# Keep imported headlines from crowding out reporter stories.
WIRE_LIMIT_PER_FEED = 8
WIRE_KEEP_DAYS = 7
WIRE_MAX_PER_CATEGORY = 24

logger = logging.getLogger(__name__)

STRIP_TAGS = re.compile(r'<[^>]+>')


def _plain_text(value: str) -> str:
    if not value:
        return ''
    text = unescape(STRIP_TAGS.sub(' ', value))
    return ' '.join(text.split())


def _entry_id(entry: dict, link: str) -> str:
    uid = (entry.get('id') or entry.get('guid') or link or entry.get('title') or '').strip()
    if len(uid) > 480:
        uid = hashlib.sha256(uid.encode()).hexdigest()
    return uid[:500]


def _entry_body(entry: dict) -> str:
    for key in ('content', 'summary', 'description'):
        val = entry.get(key)
        if isinstance(val, list) and val:
            val = val[0].get('value', '')
        if val:
            text = _plain_text(str(val))
            if len(text) >= 40:
                return text
    title = _plain_text(entry.get('title') or '')
    return title if len(title) >= 40 else f'{title}. Syndicated story imported from RSS feed.'


def ingest_source(source: NewsSource, *, limit: int = WIRE_LIMIT_PER_FEED) -> dict:
    """Fetch one feed and upsert stories. Returns stats dict."""
    stats = {'slug': source.slug, 'new': 0, 'skipped': 0, 'updated': 0, 'errors': []}
    try:
        parsed = feedparser.parse(
            source.feed_url,
            agent='CombinedAPI-RSS/1.0 (+https://mywaitime.com)',
        )
        if getattr(parsed, 'bozo', False) and not parsed.entries:
            raise ValueError(getattr(parsed, 'bozo_exception', 'Invalid feed'))
        entries = list(parsed.entries[:limit])
        for entry in entries:
            title = _plain_text(entry.get('title') or '')[:500]
            if not title:
                stats['skipped'] += 1
                continue
            link = (entry.get('link') or '')[:1000]
            ext_id = _entry_id(entry, link)
            existing = Story.objects.filter(news_source=source, external_id=ext_id).first()
            if existing:
                stats['skipped'] += 1
                continue
            body = _entry_body(entry)[:50000]
            media_urls = []
            if link:
                media_urls = [link]
            for enc in entry.get('enclosures') or []:
                href = enc.get('href') or enc.get('url')
                if href and href not in media_urls:
                    media_urls.append(href)
            pub = entry.get('published_parsed') or entry.get('updated_parsed')
            published_at = None
            if pub:
                try:
                    published_at = timezone.make_aware(dt(*pub[:6]))
                except Exception:
                    published_at = None
            if published_at is None and entry.get('published'):
                published_at = parse_datetime(str(entry['published']))

            status = Story.Status.PUBLISHED if source.auto_publish else Story.Status.PENDING
            story = Story(
                title=title,
                body=body,
                category=source.category if source.category in dict(Story.CATEGORY_CHOICES) else 'world',
                status=status,
                media_urls=media_urls,
                location=source.region or '',
                language=source.language or 'en',
                source=f'rss:{source.slug}',
                news_source=source,
                external_id=ext_id,
                external_url=link,
                is_external=True,
                city=source.region or '',
                country=source.region or '',
                published_at=published_at if status == Story.Status.PUBLISHED else None,
            )
            apply_truth_to_story(story)
            story.save()
            stats['new'] += 1
        source.last_fetched_at = timezone.now()
        source.last_error = ''
        source.save(update_fields=['last_fetched_at', 'last_error', 'updated_at'])
    except Exception as exc:
        logger.exception('RSS ingest failed for %s: %s', source.slug, exc)
        source.last_error = str(exc)[:500]
        source.save(update_fields=['last_error', 'updated_at'])
        stats['errors'].append(str(exc))
    return stats


def prune_wire_stories(*, keep_days: int = WIRE_KEEP_DAYS, max_per_category: int = WIRE_MAX_PER_CATEGORY) -> dict:
    """Drop old RSS copies and cap each section so imports cannot fill the archive."""
    Story.objects.filter(source__startswith='rss:', is_external=False).update(is_external=True)
    wire = Q(is_external=True) | Q(source__startswith='rss:')
    cutoff = timezone.now() - timedelta(days=keep_days)
    deleted_old = 0
    while True:
        ids = list(
            Story.objects.filter(wire)
            .filter(Q(published_at__lt=cutoff) | Q(published_at__isnull=True, created_at__lt=cutoff))
            .values_list('id', flat=True)[:500]
        )
        if not ids:
            break
        deleted_old += Story.objects.filter(id__in=ids).delete()[0]
    deleted_cap = 0
    for category, _label in Story.CATEGORY_CHOICES:
        extra = list(
            Story.objects.filter(wire, category=category, status=Story.Status.PUBLISHED)
            .order_by('-published_at', '-created_at')
            .values_list('id', flat=True)[max_per_category:]
        )
        for i in range(0, len(extra), 500):
            deleted_cap += Story.objects.filter(id__in=extra[i:i + 500]).delete()[0]
    return {'deleted_old': deleted_old, 'deleted_cap': deleted_cap}


def ingest_feeds(*, slug: str | None = None, all_enabled: bool = False, limit_per_feed: int = WIRE_LIMIT_PER_FEED) -> dict:
    limit_per_feed = max(1, min(int(limit_per_feed or WIRE_LIMIT_PER_FEED), WIRE_LIMIT_PER_FEED))
    qs = NewsSource.objects.filter(enabled=True)
    if slug:
        qs = qs.filter(slug=slug)
    elif not all_enabled:
        return {'error': 'Specify slug or all=true', 'code': 'bad_request'}
    if not qs.exists():
        return {'error': 'No matching news sources', 'code': 'not_found'}
    results = []
    total_new = total_skipped = 0
    errors = []
    for source in qs:
        row = ingest_source(source, limit=limit_per_feed)
        results.append(row)
        total_new += row['new']
        total_skipped += row['skipped']
        errors.extend(row.get('errors') or [])
    pruned = prune_wire_stories()
    return {
        'api_version': 'v1',
        'kind': 'rss_ingest',
        'ingested': total_new,
        'skipped': total_skipped,
        'sources': results,
        'errors': errors,
        'pruned': pruned,
    }


DEFAULT_NEWS_SOURCES = [
    {
        'slug': 'bbc-world',
        'name': 'BBC News — World',
        'description': 'BBC World news headlines',
        'feed_url': 'https://feeds.bbci.co.uk/news/world/rss.xml',
        'category': 'world', 'region': 'uk', 'language': 'en', 'icon': 'bbc', 'sort_order': 10,
    },
    {
        'slug': 'bbc-uk',
        'name': 'BBC News — UK',
        'description': 'BBC UK national news',
        'feed_url': 'https://feeds.bbci.co.uk/news/uk/rss.xml',
        'category': 'local', 'region': 'uk', 'language': 'en', 'icon': 'bbc', 'sort_order': 20,
    },
    {
        'slug': 'bbc-tech',
        'name': 'BBC News — Technology',
        'description': 'BBC technology headlines',
        'feed_url': 'https://feeds.bbci.co.uk/news/technology/rss.xml',
        'category': 'tech', 'region': 'uk', 'language': 'en', 'icon': 'bbc', 'sort_order': 30,
    },
    {
        'slug': 'bbc-business',
        'name': 'BBC News — Business',
        'description': 'BBC business and economy headlines',
        'feed_url': 'https://feeds.bbci.co.uk/news/business/rss.xml',
        'category': 'business', 'region': 'uk', 'language': 'en', 'icon': 'bbc', 'sort_order': 35,
    },
    {
        'slug': 'bbc-politics',
        'name': 'BBC News — Politics',
        'description': 'BBC UK and world politics',
        'feed_url': 'https://feeds.bbci.co.uk/news/politics/rss.xml',
        'category': 'politics', 'region': 'uk', 'language': 'en', 'icon': 'bbc', 'sort_order': 36,
    },
    {
        'slug': 'bbc-science',
        'name': 'BBC News — Science & Environment',
        'description': 'BBC science and environment',
        'feed_url': 'https://feeds.bbci.co.uk/news/science_and_environment/rss.xml',
        'category': 'science', 'region': 'uk', 'language': 'en', 'icon': 'bbc', 'sort_order': 37,
    },
    {
        'slug': 'bbc-health',
        'name': 'BBC News — Health',
        'description': 'BBC health headlines',
        'feed_url': 'https://feeds.bbci.co.uk/news/health/rss.xml',
        'category': 'health', 'region': 'uk', 'language': 'en', 'icon': 'bbc', 'sort_order': 38,
    },
    {
        'slug': 'bbc-entertainment',
        'name': 'BBC News — Entertainment & Arts',
        'description': 'BBC entertainment and arts',
        'feed_url': 'https://feeds.bbci.co.uk/news/entertainment_and_arts/rss.xml',
        'category': 'entertainment', 'region': 'uk', 'language': 'en', 'icon': 'bbc', 'sort_order': 39,
    },
    {
        'slug': 'google-news-top',
        'name': 'Google News — Top stories',
        'description': 'Google News top headlines (US English)',
        'feed_url': 'https://news.google.com/rss?hl=en-US&gl=US&ceid=US:en',
        'category': 'world', 'region': 'us', 'language': 'en', 'icon': 'google', 'sort_order': 40,
    },
    {
        'slug': 'google-news-local',
        'name': 'Google News — Local',
        'description': 'Google News local/community stories',
        'feed_url': 'https://news.google.com/rss/search?q=local+news&hl=en-US&gl=US&ceid=US:en',
        'category': 'local', 'region': 'us', 'language': 'en', 'icon': 'google', 'sort_order': 50,
    },
    {
        'slug': 'google-news-politics',
        'name': 'Google News — Politics',
        'description': 'Google News politics headlines',
        'feed_url': 'https://news.google.com/rss/search?q=politics&hl=en-US&gl=US&ceid=US:en',
        'category': 'politics', 'region': 'us', 'language': 'en', 'icon': 'google', 'sort_order': 55,
    },
    {
        'slug': 'google-news-business',
        'name': 'Google News — Business',
        'description': 'Google News business headlines',
        'feed_url': 'https://news.google.com/rss/search?q=business&hl=en-US&gl=US&ceid=US:en',
        'category': 'business', 'region': 'us', 'language': 'en', 'icon': 'google', 'sort_order': 56,
    },
    {
        'slug': 'google-news-tech',
        'name': 'Google News — Technology',
        'description': 'Google News technology headlines',
        'feed_url': 'https://news.google.com/rss/search?q=technology&hl=en-US&gl=US&ceid=US:en',
        'category': 'tech', 'region': 'us', 'language': 'en', 'icon': 'google', 'sort_order': 57,
    },
    {
        'slug': 'google-news-science',
        'name': 'Google News — Science',
        'description': 'Google News science headlines',
        'feed_url': 'https://news.google.com/rss/search?q=science&hl=en-US&gl=US&ceid=US:en',
        'category': 'science', 'region': 'us', 'language': 'en', 'icon': 'google', 'sort_order': 58,
    },
    {
        'slug': 'google-news-health',
        'name': 'Google News — Health',
        'description': 'Google News health headlines',
        'feed_url': 'https://news.google.com/rss/search?q=health&hl=en-US&gl=US&ceid=US:en',
        'category': 'health', 'region': 'us', 'language': 'en', 'icon': 'google', 'sort_order': 59,
    },
    {
        'slug': 'google-news-sports',
        'name': 'Google News — Sports',
        'description': 'Google News sports headlines',
        'feed_url': 'https://news.google.com/rss/search?q=sports&hl=en-US&gl=US&ceid=US:en',
        'category': 'sports', 'region': 'us', 'language': 'en', 'icon': 'google', 'sort_order': 61,
    },
    {
        'slug': 'google-news-entertainment',
        'name': 'Google News — Entertainment',
        'description': 'Google News entertainment headlines',
        'feed_url': 'https://news.google.com/rss/search?q=entertainment&hl=en-US&gl=US&ceid=US:en',
        'category': 'entertainment', 'region': 'us', 'language': 'en', 'icon': 'google', 'sort_order': 62,
    },
    {
        'slug': 'npr-news',
        'name': 'NPR News',
        'description': 'National Public Radio top stories',
        'feed_url': 'https://feeds.npr.org/1001/rss.xml',
        'category': 'world', 'region': 'us', 'language': 'en', 'icon': 'npr', 'sort_order': 70,
    },
    {
        'slug': 'npr-health',
        'name': 'NPR — Health',
        'description': 'NPR health section',
        'feed_url': 'https://feeds.npr.org/1007/rss.xml',
        'category': 'health', 'region': 'us', 'language': 'en', 'icon': 'npr', 'sort_order': 71,
    },
    {
        'slug': 'guardian-science',
        'name': 'The Guardian — Science',
        'description': 'Guardian science section',
        'feed_url': 'https://www.theguardian.com/science/rss',
        'category': 'science', 'region': 'uk', 'language': 'en', 'icon': 'guardian', 'sort_order': 80,
    },
    {
        'slug': 'guardian-sport',
        'name': 'The Guardian — Sport',
        'description': 'Guardian sport section',
        'feed_url': 'https://www.theguardian.com/sport/rss',
        'category': 'sports', 'region': 'uk', 'language': 'en', 'icon': 'guardian', 'sort_order': 81,
    },
    {
        'slug': 'guardian-culture',
        'name': 'The Guardian — Culture',
        'description': 'Guardian culture / entertainment',
        'feed_url': 'https://www.theguardian.com/culture/rss',
        'category': 'entertainment', 'region': 'uk', 'language': 'en', 'icon': 'guardian', 'sort_order': 82,
    },
    {
        'slug': 'espn-top',
        'name': 'ESPN — Top',
        'description': 'ESPN top sports headlines',
        'feed_url': 'https://www.espn.com/espn/rss/news',
        'category': 'sports', 'region': 'us', 'language': 'en', 'icon': 'espn', 'sort_order': 90,
    },
    {
        'slug': 'reuters-world',
        'name': 'Reuters — World',
        'description': 'Reuters world news (disabled — feed often blocked)',
        'feed_url': 'https://feeds.reuters.com/reuters/worldNews',
        'category': 'world', 'region': 'global', 'language': 'en', 'icon': 'reuters',
        'sort_order': 100, 'enabled': False,
    },
]


def seed_default_news_sources() -> int:
    created = 0
    for row in DEFAULT_NEWS_SOURCES:
        payload = dict(row)
        slug = payload.pop('slug')
        _, was_created = NewsSource.objects.update_or_create(slug=slug, defaults=payload)
        if was_created:
            created += 1
    return created
