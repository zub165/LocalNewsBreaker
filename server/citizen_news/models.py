import uuid
from django.db import models
from django.utils import timezone

class Story(models.Model):
    class Status(models.TextChoices):
        DRAFT = 'draft', 'Draft'
        PENDING = 'pending', 'Pending review'
        PUBLISHED = 'published', 'Published'
        REJECTED = 'rejected', 'Rejected'

    CATEGORY_CHOICES = [
        ('local', 'Local'), ('politics', 'Politics'), ('sports', 'Sports'),
        ('business', 'Business'), ('tech', 'Tech'), ('health', 'Health'),
        ('science', 'Science'), ('entertainment', 'Entertainment'),
        ('culture', 'Culture'), ('world', 'World'), ('other', 'Other'),
    ]

    PUBLISH_TARGETS = ('online', 'blog', 'newspaper')
    FORMAT_CHOICES = [
        ('news', 'News report'), ('blog', 'Blog post'), ('opinion', 'Opinion'),
        ('audio', 'Audio report'), ('video', 'Video report'), ('photo', 'Photo story'),
    ]
    RTL_LANGUAGES = ('ar', 'ur', 'fa', 'ps', 'sd', 'he', 'yi', 'ug', 'ckb', 'dv')

    author = models.ForeignKey(
        'auth.User', on_delete=models.SET_NULL, null=True, blank=True, related_name='stories',
    )
    title = models.CharField(max_length=500)
    subhead = models.CharField(max_length=300, blank=True, default='')
    byline = models.CharField(max_length=200, blank=True, default='')
    body = models.TextField()
    summary = models.CharField(max_length=1000, blank=True, default='')
    story_format = models.CharField(max_length=20, choices=FORMAT_CHOICES, default='news', db_index=True)
    publish_targets = models.JSONField(default=list, blank=True)
    tags = models.JSONField(default=list, blank=True)
    translations = models.JSONField(default=dict, blank=True)
    category = models.CharField(max_length=50, choices=CATEGORY_CHOICES, default='local', db_index=True)
    status = models.CharField(max_length=20, choices=Status.choices, default=Status.PENDING, db_index=True)
    truth_index = models.FloatField(null=True, blank=True, db_index=True)
    truth_rationale = models.TextField(blank=True, default='')
    model_version = models.CharField(max_length=64, blank=True, default='heuristic_v1')
    media_urls = models.JSONField(default=list, blank=True)
    location = models.CharField(max_length=200, blank=True, default='')
    language = models.CharField(max_length=32, blank=True, default='en')
    source = models.CharField(max_length=200, blank=True, default='citizen_app')
    news_source = models.ForeignKey(
        'NewsSource', on_delete=models.SET_NULL, null=True, blank=True, related_name='stories',
    )
    external_id = models.CharField(max_length=500, blank=True, default='', db_index=True)
    external_url = models.URLField(max_length=1000, blank=True, default='')
    is_external = models.BooleanField(default=False, db_index=True)
    city = models.CharField(max_length=100, blank=True, default='', db_index=True)
    country = models.CharField(max_length=100, blank=True, default='', db_index=True)
    created_at = models.DateTimeField(auto_now_add=True, db_index=True)
    updated_at = models.DateTimeField(auto_now=True)
    published_at = models.DateTimeField(null=True, blank=True)

    class Meta:
        ordering = ['-created_at']

    def save(self, *args, **kwargs):
        if self.status == self.Status.PUBLISHED and self.published_at is None:
            self.published_at = timezone.now()
        super().save(*args, **kwargs)

    @property
    def text_direction(self) -> str:
        return 'rtl' if (self.language or '').split('-')[0].lower() in self.RTL_LANGUAGES else 'ltr'

    @property
    def effective_targets(self) -> list:
        return [t for t in (self.publish_targets or []) if t in self.PUBLISH_TARGETS] or ['online']

    def __str__(self):
        return self.title[:80]


class NewsSource(models.Model):
    """RSS / Atom feed configured in Settings → News sources."""
    slug = models.SlugField(max_length=64, unique=True)
    name = models.CharField(max_length=200)
    description = models.CharField(max_length=500, blank=True, default='')
    feed_url = models.URLField(max_length=1000)
    category = models.CharField(max_length=50, default='world', db_index=True)
    region = models.CharField(max_length=50, blank=True, default='')
    language = models.CharField(max_length=32, blank=True, default='en')
    icon = models.CharField(max_length=32, blank=True, default='')
    enabled = models.BooleanField(default=True, db_index=True)
    auto_publish = models.BooleanField(default=True)
    sort_order = models.IntegerField(default=0)
    last_fetched_at = models.DateTimeField(null=True, blank=True)
    last_error = models.TextField(blank=True, default='')
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ['sort_order', 'name']

    def __str__(self):
        return self.name


class Edition(models.Model):
    edition_date = models.DateField(unique=True, db_index=True)
    headline = models.CharField(max_length=500, blank=True, default='')
    story_ids = models.JSONField(default=list, blank=True)
    released = models.BooleanField(default=False, db_index=True)
    released_at = models.DateTimeField(null=True, blank=True)
    pdf_file = models.FileField(upload_to='editions/', blank=True, null=True)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ['-edition_date']

    def __str__(self):
        return f'Edition {self.edition_date}'


class ReleaseTask(models.Model):
    user = models.ForeignKey('auth.User', on_delete=models.CASCADE, related_name='release_tasks')
    title = models.CharField(max_length=500)
    completed = models.BooleanField(default=False, db_index=True)
    sort_order = models.IntegerField(default=0)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ['sort_order', '-created_at']

    def __str__(self):
        return self.title[:80]


class Material(models.Model):
    CATEGORY_CHOICES = [
        ('structural', 'Structural'), ('finishing', 'Finishing'),
        ('electrical', 'Electrical'), ('plumbing', 'Plumbing'),
        ('hvac', 'HVAC'), ('roofing', 'Roofing'),
        ('foundation', 'Foundation'), ('general', 'General'),
    ]
    name = models.CharField(max_length=200)
    category = models.CharField(max_length=50, choices=CATEGORY_CHOICES, default='general')
    unit = models.CharField(max_length=50)
    unit_price = models.DecimalField(max_digits=12, decimal_places=2)
    region = models.CharField(max_length=50, blank=True, default='')
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ['name']
        indexes = [models.Index(fields=['name']), models.Index(fields=['category'])]

    def __str__(self):
        return f'{self.name} ({self.unit})'


class Unit(models.Model):
    CATEGORY_CHOICES = [
        ('area', 'Area'), ('length', 'Length'), ('volume', 'Volume'),
        ('weight', 'Weight'), ('temperature', 'Temperature'),
    ]
    name = models.CharField(max_length=100)
    abbreviation = models.CharField(max_length=20)
    category = models.CharField(max_length=50, choices=CATEGORY_CHOICES)
    to_si_factor = models.FloatField(help_text='Multiply by this to convert to SI base unit')

    class Meta:
        ordering = ['category', 'name']

    def __str__(self):
        return f'{self.abbreviation} ({self.name})'


class Project(models.Model):
    STATUS_CHOICES = [
        ('planning', 'Planning'), ('in_progress', 'In Progress'),
        ('completed', 'Completed'), ('on_hold', 'On Hold'),
    ]
    client_uuid = models.CharField(max_length=64, blank=True, default='', db_index=True)
    name = models.CharField(max_length=200)
    description = models.TextField(blank=True, default='')
    location = models.CharField(max_length=200, blank=True, default='')
    region = models.CharField(max_length=50, blank=True, default='')
    area_sqft = models.FloatField(null=True, blank=True)
    bathrooms = models.IntegerField(default=1)
    floors = models.IntegerField(default=1)
    status = models.CharField(max_length=20, choices=STATUS_CHOICES, default='planning')
    floor_plan_rooms = models.JSONField(default=dict, blank=True)
    estimate_snapshot = models.JSONField(default=dict, blank=True)
    project_todos = models.JSONField(default=list, blank=True)
    last_synced_at = models.DateTimeField(null=True, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ['-created_at']

    def __str__(self):
        return self.name


class BOQItem(models.Model):
    project = models.ForeignKey(Project, on_delete=models.CASCADE, related_name='boq_items')
    item_code = models.CharField(max_length=50, blank=True, default='')
    description = models.TextField()
    quantity = models.DecimalField(max_digits=12, decimal_places=2)
    unit = models.CharField(max_length=50)
    rate = models.DecimalField(max_digits=12, decimal_places=2)
    amount = models.DecimalField(max_digits=14, decimal_places=2, blank=True, null=True)
    category = models.CharField(max_length=50, blank=True, default='')

    class Meta:
        ordering = ['project', 'item_code']

    def save(self, *args, **kwargs):
        self.amount = self.rate * self.quantity
        super().save(*args, **kwargs)

    def __str__(self):
        return f'{self.item_code} - {self.description[:50]}'


class ReferenceItem(models.Model):
    title = models.CharField(max_length=200)
    category = models.CharField(max_length=50)
    content = models.TextField()
    source = models.CharField(max_length=200, blank=True, default='')
    url = models.URLField(blank=True, default='')
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ['category', 'title']

    def __str__(self):
        return self.title


class CostIndex(models.Model):
    region = models.CharField(max_length=50)
    year = models.IntegerField()
    month = models.IntegerField()
    index_value = models.FloatField()
    source = models.CharField(max_length=200, blank=True, default='')

    class Meta:
        ordering = ['region', '-year', '-month']
        unique_together = ['region', 'year', 'month']

    def __str__(self):
        return f'{self.region} {self.year}-{self.month:02d}: {self.index_value}'


class GalleryItem(models.Model):
    title = models.CharField(max_length=200)
    description = models.TextField(blank=True, default='')
    image = models.ImageField(upload_to='gallery/')
    category = models.CharField(max_length=50, blank=True, default='')
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ['-created_at']

    def __str__(self):
        return self.title


class Phase(models.Model):
    name = models.CharField(max_length=200)
    description = models.TextField(blank=True, default='')
    order = models.IntegerField()
    default_duration_weeks = models.IntegerField(default=4)

    class Meta:
        ordering = ['order']

    def __str__(self):
        return self.name


class Estimate(models.Model):
    project = models.ForeignKey(Project, on_delete=models.CASCADE, null=True, blank=True, related_name='estimates')
    phase = models.ForeignKey(Phase, on_delete=models.SET_NULL, null=True, blank=True)
    item_name = models.CharField(max_length=200)
    description = models.TextField(blank=True, default='')
    quantity = models.DecimalField(max_digits=12, decimal_places=2)
    unit = models.CharField(max_length=50)
    rate = models.DecimalField(max_digits=12, decimal_places=2)
    amount = models.DecimalField(max_digits=14, decimal_places=2, blank=True, null=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ['-created_at']

    def save(self, *args, **kwargs):
        self.amount = self.rate * self.quantity
        super().save(*args, **kwargs)

    def __str__(self):
        return self.item_name


class FloorPlan(models.Model):
    project = models.ForeignKey(Project, on_delete=models.CASCADE, null=True, blank=True, related_name='floor_plans')
    title = models.CharField(max_length=200)
    description = models.TextField(blank=True, default='')
    rooms_json = models.JSONField(default=list, blank=True)
    image = models.ImageField(upload_to='floor_plans/', blank=True, null=True)
    sqft = models.FloatField(null=True, blank=True)
    bedrooms = models.IntegerField(default=1)
    bathrooms = models.IntegerField(default=1)
    floors = models.IntegerField(default=1)
    model_3d = models.FileField(upload_to='floor_plans/3d/', blank=True, null=True, help_text='3D model file (OBJ, GLTF, STL)')
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ['-created_at']

    def __str__(self):
        return self.title


class Contractor(models.Model):
    name = models.CharField(max_length=200)
    company = models.CharField(max_length=200, blank=True, default='')
    specialty = models.CharField(max_length=200, blank=True, default='')
    phone = models.CharField(max_length=50, blank=True, default='')
    email = models.EmailField(blank=True, default='')
    rating = models.FloatField(default=0.0)
    region = models.CharField(max_length=50, blank=True, default='')
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ['name']

    def __str__(self):
        return self.name


class Preference(models.Model):
    user = models.ForeignKey('auth.User', on_delete=models.CASCADE, null=True, blank=True)
    key = models.CharField(max_length=100)
    value = models.JSONField(default=dict, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ['key']
        unique_together = ['user', 'key']

    def __str__(self):
        return f'{self.key}={self.value}'


DEFAULT_USER_SETTINGS = {
    'theme': 'system',
    'language': 'en',
    'notifications_enabled': True,
    'email_digest_enabled': False,
    'preferred_categories': ['local', 'world'],
    'location': '',
    'home_city': '',
    'home_country': '',
    'default_news_tab': 'local',
    'editor_notifications': True,
    'rss_sync_enabled': True,
}


class UserSettings(models.Model):
    user = models.OneToOneField(
        'auth.User', on_delete=models.CASCADE, related_name='app_settings',
    )
    data = models.JSONField(default=dict, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        verbose_name_plural = 'User settings'

    def merged(self) -> dict:
        out = dict(DEFAULT_USER_SETTINGS)
        if isinstance(self.data, dict):
            out.update(self.data)
        return out

    def __str__(self):
        return f'settings:{self.user_id}'
