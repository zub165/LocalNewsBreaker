from django.contrib import admin
from .models import Story, Edition, ReleaseTask, NewsSource, UserSettings


@admin.register(NewsSource)
class NewsSourceAdmin(admin.ModelAdmin):
    list_display = ['name', 'slug', 'category', 'enabled', 'auto_publish', 'last_fetched_at', 'sort_order']
    list_filter = ['enabled', 'category', 'region']
    search_fields = ['name', 'slug', 'feed_url']
    ordering = ['sort_order', 'name']
    actions = ['mark_enabled', 'mark_disabled']

    @admin.action(description='Enable selected sources')
    def mark_enabled(self, request, queryset):
        queryset.update(enabled=True)

    @admin.action(description='Disable selected sources')
    def mark_disabled(self, request, queryset):
        queryset.update(enabled=False)


@admin.register(Story)
class StoryAdmin(admin.ModelAdmin):
    list_display = ['title', 'status', 'category', 'truth_index', 'author', 'created_at', 'published_at']
    search_fields = ['title', 'body']
    list_filter = ['status', 'category', 'language', 'created_at']
    ordering = ['-created_at']
    actions = ['mark_published']

    @admin.action(description='Publish selected stories')
    def mark_published(self, request, queryset):
        from django.utils import timezone
        now = timezone.now()
        for story in queryset:
            story.status = Story.Status.PUBLISHED
            if story.published_at is None:
                story.published_at = now
            story.save()


@admin.register(Edition)
class EditionAdmin(admin.ModelAdmin):
    list_display = ['edition_date', 'headline', 'released', 'released_at', 'created_at']
    list_filter = ['released', 'edition_date']
    ordering = ['-edition_date']


@admin.register(ReleaseTask)
class ReleaseTaskAdmin(admin.ModelAdmin):
    list_display = ['title', 'user', 'completed', 'sort_order', 'updated_at']
    list_filter = ['completed']
    search_fields = ['title', 'user__username']


@admin.register(UserSettings)
class UserSettingsAdmin(admin.ModelAdmin):
    list_display = ['user', 'updated_at', 'created_at']
    search_fields = ['user__username', 'user__email']
    readonly_fields = ['created_at', 'updated_at']
