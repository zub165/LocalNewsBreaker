from django.db import migrations, models
import django.db.models.deletion


def seed_sources(apps, schema_editor):
    NewsSource = apps.get_model('citizen_news', 'NewsSource')
    defaults = [
        ('bbc-world', 'BBC News — World', 'https://feeds.bbci.co.uk/news/world/rss.xml', 'world', 'uk', 'bbc', 10),
        ('bbc-uk', 'BBC News — UK', 'https://feeds.bbci.co.uk/news/uk/rss.xml', 'local', 'uk', 'bbc', 20),
        ('bbc-tech', 'BBC News — Technology', 'https://feeds.bbci.co.uk/news/technology/rss.xml', 'tech', 'uk', 'bbc', 30),
        ('google-news-top', 'Google News — Top stories', 'https://news.google.com/rss?hl=en-US&gl=US&ceid=US:en', 'world', 'us', 'google', 40),
        ('google-news-local', 'Google News — Local', 'https://news.google.com/rss/search?q=local+news&hl=en-US&gl=US&ceid=US:en', 'local', 'us', 'google', 50),
        ('npr-news', 'NPR News', 'https://feeds.npr.org/1001/rss.xml', 'world', 'us', 'npr', 60),
        ('reuters-world', 'Reuters — World', 'https://feeds.reuters.com/reuters/worldNews', 'world', 'global', 'reuters', 70),
    ]
    for slug, name, url, cat, region, icon, order in defaults:
        NewsSource.objects.update_or_create(
            slug=slug,
            defaults={
                'name': name, 'feed_url': url, 'category': cat, 'region': region,
                'icon': icon, 'sort_order': order, 'enabled': True, 'auto_publish': True,
                'language': 'en', 'description': f'RSS feed: {name}',
            },
        )


class Migration(migrations.Migration):

    dependencies = [
        ('citizen_news', '0006_project_sync_fields_floorplan_rooms'),
    ]

    operations = [
        migrations.CreateModel(
            name='NewsSource',
            fields=[
                ('id', models.BigAutoField(auto_created=True, primary_key=True, serialize=False, verbose_name='ID')),
                ('slug', models.SlugField(max_length=64, unique=True)),
                ('name', models.CharField(max_length=200)),
                ('description', models.CharField(blank=True, default='', max_length=500)),
                ('feed_url', models.URLField(max_length=1000)),
                ('category', models.CharField(db_index=True, default='world', max_length=50)),
                ('region', models.CharField(blank=True, default='', max_length=50)),
                ('language', models.CharField(blank=True, default='en', max_length=32)),
                ('icon', models.CharField(blank=True, default='', max_length=32)),
                ('enabled', models.BooleanField(db_index=True, default=True)),
                ('auto_publish', models.BooleanField(default=True)),
                ('sort_order', models.IntegerField(default=0)),
                ('last_fetched_at', models.DateTimeField(blank=True, null=True)),
                ('last_error', models.TextField(blank=True, default='')),
                ('created_at', models.DateTimeField(auto_now_add=True)),
                ('updated_at', models.DateTimeField(auto_now=True)),
            ],
            options={'ordering': ['sort_order', 'name']},
        ),
        migrations.AddField(
            model_name='story',
            name='external_id',
            field=models.CharField(blank=True, db_index=True, default='', max_length=500),
        ),
        migrations.AddField(
            model_name='story',
            name='external_url',
            field=models.URLField(blank=True, default='', max_length=1000),
        ),
        migrations.AddField(
            model_name='story',
            name='news_source',
            field=models.ForeignKey(
                blank=True, null=True, on_delete=django.db.models.deletion.SET_NULL,
                related_name='stories', to='citizen_news.newssource',
            ),
        ),
        migrations.RunPython(seed_sources, migrations.RunPython.noop),
    ]
