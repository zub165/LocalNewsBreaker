from django.db import migrations, models


class Migration(migrations.Migration):

    dependencies = [
        ('citizen_news', '0009_story_summary'),
    ]

    operations = [
        migrations.AddField(
            model_name='story',
            name='is_external',
            field=models.BooleanField(db_index=True, default=False),
        ),
        migrations.AddField(
            model_name='story',
            name='city',
            field=models.CharField(blank=True, db_index=True, default='', max_length=100),
        ),
        migrations.AddField(
            model_name='story',
            name='country',
            field=models.CharField(blank=True, db_index=True, default='', max_length=100),
        ),
    ]
