from django.db import migrations, models


class Migration(migrations.Migration):

    dependencies = [
        ('citizen_news', '0005_story_category_author_edition_releasetask'),
    ]

    operations = [
        migrations.AddField(
            model_name='project',
            name='client_uuid',
            field=models.CharField(blank=True, db_index=True, default='', max_length=64),
        ),
        migrations.AddField(
            model_name='project',
            name='estimate_snapshot',
            field=models.JSONField(blank=True, default=dict),
        ),
        migrations.AddField(
            model_name='project',
            name='floor_plan_rooms',
            field=models.JSONField(blank=True, default=dict),
        ),
        migrations.AddField(
            model_name='project',
            name='last_synced_at',
            field=models.DateTimeField(blank=True, null=True),
        ),
        migrations.AddField(
            model_name='project',
            name='project_todos',
            field=models.JSONField(blank=True, default=list),
        ),
        migrations.AddField(
            model_name='floorplan',
            name='rooms_json',
            field=models.JSONField(blank=True, default=list),
        ),
    ]
