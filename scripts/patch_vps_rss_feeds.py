#!/usr/bin/env python3
"""Patch combined-backend citizen_news RSS categories + default feeds on VPS."""
from __future__ import annotations

import re
from pathlib import Path

ROOT = Path("/home/newgen/combined-backend/citizen_news")
MODELS = ROOT / "models.py"
RSS = ROOT / "rss_service.py"

NEW_CATEGORY_CHOICES = """    CATEGORY_CHOICES = [
        ('local', 'Local'), ('politics', 'Politics'), ('sports', 'Sports'),
        ('business', 'Business'), ('tech', 'Tech'), ('health', 'Health'),
        ('science', 'Science'), ('entertainment', 'Entertainment'),
        ('culture', 'Culture'), ('world', 'World'), ('other', 'Other'),
    ]"""

OLD_CATEGORY_CHOICES = """    CATEGORY_CHOICES = [
        ('local', 'Local'), ('politics', 'Politics'), ('sports', 'Sports'),
        ('business', 'Business'), ('tech', 'Tech'), ('health', 'Health'),
        ('culture', 'Culture'), ('world', 'World'), ('other', 'Other'),
    ]"""

DEFAULT_NEWS_SOURCES = r'''DEFAULT_NEWS_SOURCES = [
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
'''

NEW_SEED = '''def seed_default_news_sources() -> int:
    created = 0
    for row in DEFAULT_NEWS_SOURCES:
        payload = dict(row)
        slug = payload.pop('slug')
        _, was_created = NewsSource.objects.update_or_create(slug=slug, defaults=payload)
        if was_created:
            created += 1
    return created
'''


def main() -> None:
    mt = MODELS.read_text()
    if "('science', 'Science')" not in mt:
        if OLD_CATEGORY_CHOICES not in mt:
            raise SystemExit("models CATEGORY_CHOICES pattern not found")
        MODELS.write_text(mt.replace(OLD_CATEGORY_CHOICES, NEW_CATEGORY_CHOICES, 1))
        print("patched models.py")
    else:
        print("models.py already has science/entertainment")

    t = RSS.read_text()
    i = t.find("DEFAULT_NEWS_SOURCES = [")
    if i < 0:
        raise SystemExit("DEFAULT_NEWS_SOURCES not found")
    m = re.search(r"def seed_default_news_sources\(\) -> int:.*?return created\n", t[i:], re.S)
    if not m:
        raise SystemExit("seed_default_news_sources not found")
    seed_abs_start = i + m.start()
    seed_abs_end = i + m.end()
    # Keep prefix before DEFAULT, replace DEFAULT+seed, keep after seed
    prefix = t[:i]
    suffix = t[seed_abs_end:]
    RSS.write_text(prefix + DEFAULT_NEWS_SOURCES + "\n\n" + NEW_SEED + suffix)
    print("patched rss_service.py")
    print("slug count:", RSS.read_text().count("'slug':"))


if __name__ == "__main__":
    main()
