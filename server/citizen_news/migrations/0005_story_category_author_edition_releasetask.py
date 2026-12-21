from django.conf import settings
from django.db import migrations, models
import django.db.models.deletion


class Migration(migrations.Migration):

    dependencies = [
        migrations.swappable_dependency(settings.AUTH_USER_MODEL),
        ('citizen_news', '0004_floorplan_model_3d'),
    ]

    operations = [
        migrations.AddField(
            model_name='story',
            name='author',
            field=models.ForeignKey(
                blank=True, null=True, on_delete=django.db.models.deletion.SET_NULL,
                related_name='stories', to=settings.AUTH_USER_MODEL,
            ),
        ),
        migrations.AddField(
            model_name='story',
            name='category',
            field=models.CharField(
                choices=[
                    ('local', 'Local'), ('politics', 'Politics'), ('sports', 'Sports'),
                    ('business', 'Business'), ('tech', 'Tech'), ('health', 'Health'),
                    ('culture', 'Culture'), ('world', 'World'), ('other', 'Other'),
                ],
                db_index=True, default='local', max_length=50,
            ),
        ),
        migrations.CreateModel(
            name='Edition',
            fields=[
                ('id', models.BigAutoField(auto_created=True, primary_key=True, serialize=False, verbose_name='ID')),
                ('edition_date', models.DateField(db_index=True, unique=True)),
                ('headline', models.CharField(blank=True, default='', max_length=500)),
                ('story_ids', models.JSONField(blank=True, default=list)),
                ('released', models.BooleanField(db_index=True, default=False)),
                ('released_at', models.DateTimeField(blank=True, null=True)),
                ('pdf_file', models.FileField(blank=True, null=True, upload_to='editions/')),
                ('created_at', models.DateTimeField(auto_now_add=True)),
                ('updated_at', models.DateTimeField(auto_now=True)),
            ],
            options={'ordering': ['-edition_date']},
        ),
        migrations.CreateModel(
            name='ReleaseTask',
            fields=[
                ('id', models.BigAutoField(auto_created=True, primary_key=True, serialize=False, verbose_name='ID')),
                ('title', models.CharField(max_length=500)),
                ('completed', models.BooleanField(db_index=True, default=False)),
                ('sort_order', models.IntegerField(default=0)),
                ('created_at', models.DateTimeField(auto_now_add=True)),
                ('updated_at', models.DateTimeField(auto_now=True)),
                ('user', models.ForeignKey(
                    on_delete=django.db.models.deletion.CASCADE,
                    related_name='release_tasks', to=settings.AUTH_USER_MODEL,
                )),
            ],
            options={'ordering': ['sort_order', '-created_at']},
        ),
    ]
