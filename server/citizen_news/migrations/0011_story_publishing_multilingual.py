from django.db import migrations, models


class Migration(migrations.Migration):

    dependencies = [
        ('citizen_news', '0010_story_geo_external'),
    ]

    operations = [
        migrations.AlterField(
            model_name='story',
            name='category',
            field=models.CharField(
                choices=[
                    ('local', 'Local'), ('politics', 'Politics'), ('sports', 'Sports'),
                    ('business', 'Business'), ('tech', 'Tech'), ('health', 'Health'),
                    ('science', 'Science'), ('entertainment', 'Entertainment'),
                    ('culture', 'Culture'), ('world', 'World'), ('other', 'Other'),
                ],
                db_index=True, default='local', max_length=50,
            ),
        ),
        migrations.AddField(
            model_name='story',
            name='subhead',
            field=models.CharField(blank=True, default='', max_length=300),
        ),
        migrations.AddField(
            model_name='story',
            name='byline',
            field=models.CharField(blank=True, default='', max_length=200),
        ),
        migrations.AddField(
            model_name='story',
            name='story_format',
            field=models.CharField(
                choices=[
                    ('news', 'News report'), ('blog', 'Blog post'), ('opinion', 'Opinion'),
                    ('audio', 'Audio report'), ('video', 'Video report'), ('photo', 'Photo story'),
                ],
                db_index=True, default='news', max_length=20,
            ),
        ),
        migrations.AddField(
            model_name='story',
            name='publish_targets',
            field=models.JSONField(blank=True, default=list),
        ),
        migrations.AddField(
            model_name='story',
            name='tags',
            field=models.JSONField(blank=True, default=list),
        ),
        migrations.AddField(
            model_name='story',
            name='translations',
            field=models.JSONField(blank=True, default=dict),
        ),
    ]
