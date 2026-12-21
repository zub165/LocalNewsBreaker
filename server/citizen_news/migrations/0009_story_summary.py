from django.db import migrations, models


class Migration(migrations.Migration):

    dependencies = [
        ('citizen_news', '0008_usersettings'),
    ]

    operations = [
        migrations.AddField(
            model_name='story',
            name='summary',
            field=models.CharField(blank=True, default='', max_length=1000),
        ),
    ]
