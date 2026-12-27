"""Cron-friendly RSS ingest for unified server-side news feed."""
from django.core.management.base import BaseCommand

from citizen_news.rss_service import ingest_feeds, prune_wire_stories, seed_default_news_sources


class Command(BaseCommand):
    help = 'Ingest enabled RSS feeds into Story records (unified feed for mobile/web).'

    def add_arguments(self, parser):
        parser.add_argument('--seed', action='store_true', help='Seed default news sources first')
        parser.add_argument('--slug', type=str, default='', help='Ingest one source slug')
        parser.add_argument('--limit', type=int, default=8, help='Max items per feed')
        parser.add_argument('--prune-only', action='store_true', help='Only prune old RSS stories')

    def handle(self, *args, **options):
        if options['seed']:
            created = seed_default_news_sources()
            self.stdout.write(f'Seeded news sources (new={created})')
        if options['prune_only']:
            pruned = prune_wire_stories()
            self.stdout.write(f"RSS prune: old={pruned['deleted_old']} cap={pruned['deleted_cap']}")
            return
        slug = (options['slug'] or '').strip()
        if slug:
            result = ingest_feeds(slug=slug, limit_per_feed=options['limit'])
        else:
            result = ingest_feeds(all_enabled=True, limit_per_feed=options['limit'])
        self.stdout.write(
            f"RSS ingest: new={result.get('ingested', 0)} skipped={result.get('skipped', 0)} "
            f"errors={len(result.get('errors') or [])}"
        )
        if result.get('errors'):
            for err in result['errors']:
                self.stderr.write(str(err))
