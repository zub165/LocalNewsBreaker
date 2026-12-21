from django.db import models
from django.conf import settings

class Story(models.Model):
    CATEGORY_CHOICES = [
        ('world', 'World'),
        ('politics', 'Politics'),
        ('business', 'Business'),
        ('tech', 'Tech'),
        ('science', 'Science'),
        ('health', 'Health'),
        ('sports', 'Sports'),
        ('entertainment', 'Entertainment'),
        ('local', 'Local'),
    ]
    
    STATUS_CHOICES = [
        ('draft', 'Draft'),
        ('pending', 'Pending'),
        ('published', 'Published'),
        ('rejected', 'Rejected'),
    ]

    title = models.CharField(max_length=500)
    body = models.TextField()
    status = models.CharField(max_length=20, choices=STATUS_CHOICES, default='draft')
    category = models.CharField(max_length=20, choices=CATEGORY_CHOICES, default='world')
    truth_index = models.FloatField(null=True, blank=True)
    truth_rationale = models.TextField(blank=True, default='')
    media_urls = models.JSONField(default=list, blank=True)
    location = models.CharField(max_length=200, blank=True, default='')
    language = models.CharField(max_length=10, default='en')
    source = models.CharField(max_length=100, default='citizen_app')
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)
    published_at = models.DateTimeField(null=True, blank=True)

    class Meta:
        ordering = ['-created_at']

    def __str__(self):
        return self.title


class UserSettings(models.Model):
    CATEGORY_CHOICES = Story.CATEGORY_CHOICES
    LANGUAGE_CHOICES = [
        ('en', 'English'),
        ('es', 'Spanish'),
    ]

    user = models.OneToOneField(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name='newsbreaker_settings',
    )
    dark_mode = models.BooleanField(default=False)
    notifications_enabled = models.BooleanField(default=True)
    default_category = models.CharField(max_length=20, choices=CATEGORY_CHOICES, default='local')
    language = models.CharField(max_length=10, choices=LANGUAGE_CHOICES, default='en')
    updated_at = models.DateTimeField(auto_now=True)

    def __str__(self):
        return f'Settings for {self.user_id}'