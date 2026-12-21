from rest_framework import serializers
from django.contrib.auth.models import User
from .models import (
    Story, Material, Unit, Project, BOQItem, ReferenceItem,
    CostIndex, GalleryItem, Phase, Estimate, FloorPlan, Contractor, Preference,
    Edition, ReleaseTask, NewsSource, UserSettings, DEFAULT_USER_SETTINGS,
)

from .story_fields import (
    story_summary, normalize_truth_index, user_role, clean_language, clean_targets,
    clean_tags, clean_translations,
)


class UserSerializer(serializers.ModelSerializer):
    role = serializers.SerializerMethodField()

    class Meta:
        model = User
        fields = ('id', 'username', 'email', 'first_name', 'last_name', 'date_joined',
                  'role', 'is_staff', 'is_superuser')
        read_only_fields = ('id', 'date_joined', 'is_staff', 'is_superuser')

    def get_role(self, obj):
        return user_role(obj)


class UserSettingsPatchSerializer(serializers.Serializer):
    theme = serializers.ChoiceField(choices=['light', 'dark', 'system'], required=False)
    language = serializers.CharField(max_length=32, required=False)
    notifications_enabled = serializers.BooleanField(required=False)
    email_digest_enabled = serializers.BooleanField(required=False)
    preferred_categories = serializers.ListField(
        child=serializers.CharField(max_length=50), required=False, allow_empty=True,
    )
    location = serializers.CharField(max_length=200, required=False, allow_blank=True)
    home_city = serializers.CharField(max_length=100, required=False, allow_blank=True)
    home_country = serializers.CharField(max_length=100, required=False, allow_blank=True)
    default_news_tab = serializers.CharField(max_length=50, required=False)
    editor_notifications = serializers.BooleanField(required=False)
    rss_sync_enabled = serializers.BooleanField(required=False)

    def validate_preferred_categories(self, value):
        if value is None:
            return value
        valid = {c[0] for c in Story.CATEGORY_CHOICES}
        cleaned = []
        for cat in value:
            c = (cat or '').strip().lower()[:50]
            if c and c in valid and c not in cleaned:
                cleaned.append(c)
        return cleaned or list(DEFAULT_USER_SETTINGS['preferred_categories'])

    def validate_default_news_tab(self, value):
        if value is None:
            return value
        tab = value.strip().lower()[:50]
        valid = {c[0] for c in Story.CATEGORY_CHOICES}
        if tab not in valid:
            raise serializers.ValidationError(f'Invalid tab. Choose one of: {", ".join(sorted(valid))}')
        return tab


def user_settings_payload(user, profile: UserSettings) -> dict:
    merged = profile.merged()
    return {
        'user_id': user.id,
        **merged,
        'updated_at': profile.updated_at.isoformat() if profile.updated_at else None,
    }


class StorySubmitSerializer(serializers.Serializer):
    title = serializers.CharField(max_length=500)
    body = serializers.CharField()
    category = serializers.CharField(max_length=50, required=False, allow_blank=True, default='local')
    media_urls = serializers.ListField(child=serializers.URLField(), required=False, allow_empty=True, default=list)
    location = serializers.CharField(max_length=200, required=False, allow_blank=True)
    language = serializers.CharField(max_length=32, required=False, allow_blank=True)
    source = serializers.CharField(max_length=200, required=False, allow_blank=True)
    city = serializers.CharField(max_length=100, required=False, allow_blank=True)
    country = serializers.CharField(max_length=100, required=False, allow_blank=True)
    subhead = serializers.CharField(max_length=300, required=False, allow_blank=True, default='')
    byline = serializers.CharField(max_length=200, required=False, allow_blank=True, default='')
    story_format = serializers.CharField(max_length=20, required=False, allow_blank=True, default='news')
    publish_targets = serializers.JSONField(required=False, default=list)
    tags = serializers.JSONField(required=False, default=list)
    translations = serializers.JSONField(required=False, default=dict)

    def validate_category(self, value):
        cat = (value or 'local').strip().lower()[:50] or 'local'
        valid = {c[0] for c in Story.CATEGORY_CHOICES}
        if cat not in valid:
            raise serializers.ValidationError(f'Invalid category. Choose one of: {", ".join(sorted(valid))}')
        return cat

    def validate_language(self, value):
        return clean_language(value)

    def validate_story_format(self, value):
        fmt = (value or 'news').strip().lower()
        return fmt if fmt in dict(Story.FORMAT_CHOICES) else 'news'

    def validate_publish_targets(self, value):
        return clean_targets(value)

    def validate_tags(self, value):
        return clean_tags(value)

    def validate_translations(self, value):
        return clean_translations(value)


class TranslateSerializer(serializers.Serializer):
    title = serializers.CharField(max_length=500, required=False, allow_blank=True, default='')
    subhead = serializers.CharField(max_length=300, required=False, allow_blank=True, default='')
    body = serializers.CharField(max_length=8000, required=False, allow_blank=True, default='')
    source_language = serializers.CharField(max_length=32, required=False, default='en')
    target_languages = serializers.ListField(
        child=serializers.CharField(max_length=32), min_length=1, max_length=5,
    )
    story_id = serializers.IntegerField(required=False)

    def validate_source_language(self, value):
        return clean_language(value)

    def validate_target_languages(self, value):
        out = []
        for v in value:
            code = clean_language(v)
            if code not in out:
                out.append(code)
        return out

    def validate(self, attrs):
        if not any((attrs.get(k) or '').strip() for k in ('title', 'subhead', 'body')) and not attrs.get('story_id'):
            raise serializers.ValidationError({'body': 'Nothing to translate'})
        return attrs


class AssistSerializer(serializers.Serializer):
    action = serializers.ChoiceField(choices=['headline', 'summary', 'proofread', 'blog', 'tags', 'social', 'expand'])
    title = serializers.CharField(max_length=500, required=False, allow_blank=True, default='')
    body = serializers.CharField(max_length=8000)
    language = serializers.CharField(max_length=32, required=False, default='en')

    def validate_language(self, value):
        return clean_language(value)

class AnalyzeTextSerializer(serializers.Serializer):
    title = serializers.CharField(max_length=500, required=False, allow_blank=True, default='')
    body = serializers.CharField()
    category = serializers.CharField(max_length=50, required=False, allow_blank=True, default='local')
    location = serializers.CharField(max_length=200, required=False, allow_blank=True)


class StoryListSerializer(serializers.ModelSerializer):
    author = serializers.SerializerMethodField()
    summary = serializers.SerializerMethodField()
    link = serializers.SerializerMethodField()
    truth_index = serializers.SerializerMethodField()
    direction = serializers.SerializerMethodField()
    publish_targets = serializers.SerializerMethodField()

    class Meta:
        model = Story
        fields = (
            'id', 'title', 'subhead', 'byline', 'body', 'summary', 'status', 'category', 'truth_index',
            'truth_rationale', 'model_version', 'author', 'is_external', 'link', 'media_urls', 'location',
            'city', 'country', 'language', 'direction', 'story_format', 'publish_targets', 'tags',
            'translations', 'source', 'external_url', 'created_at', 'updated_at', 'published_at',
        )

    def get_summary(self, obj):
        return story_summary(obj)

    def get_link(self, obj):
        return obj.external_url or ''

    def get_truth_index(self, obj):
        return normalize_truth_index(obj.truth_index)

    def get_direction(self, obj):
        return obj.text_direction

    def get_publish_targets(self, obj):
        return obj.effective_targets

    def get_author(self, obj):
        if not obj.author_id:
            return None
        user = obj.author
        name = (user.get_full_name() or user.username or '').strip()
        return {'id': user.id, 'username': user.username, 'name': name}


class StoryDetailSerializer(serializers.ModelSerializer):
    author = serializers.SerializerMethodField()
    summary = serializers.SerializerMethodField()
    link = serializers.SerializerMethodField()
    truth_index = serializers.SerializerMethodField()
    direction = serializers.SerializerMethodField()
    publish_targets = serializers.SerializerMethodField()

    class Meta:
        model = Story
        fields = (
            'id', 'title', 'subhead', 'byline', 'body', 'summary', 'status', 'category', 'truth_index',
            'truth_rationale', 'model_version', 'author', 'is_external', 'link', 'media_urls', 'location',
            'city', 'country', 'language', 'direction', 'story_format', 'publish_targets', 'tags',
            'translations', 'source', 'external_url', 'created_at', 'updated_at', 'published_at',
        )

    def get_summary(self, obj):
        return story_summary(obj)

    def get_link(self, obj):
        return obj.external_url or ''

    def get_truth_index(self, obj):
        return normalize_truth_index(obj.truth_index)

    def get_direction(self, obj):
        return obj.text_direction

    def get_publish_targets(self, obj):
        return obj.effective_targets

    def get_author(self, obj):
        if not obj.author_id:
            return None
        user = obj.author
        name = (user.get_full_name() or user.username or '').strip()
        return {'id': user.id, 'username': user.username, 'name': name}


class StoryApproveSerializer(serializers.Serializer):
    id = serializers.IntegerField(required=False)
    story_id = serializers.IntegerField(required=False)
    action = serializers.ChoiceField(
        choices=['approve', 'reject', 'publish'],
        required=False,
        default='approve',
    )
    status = serializers.ChoiceField(
        choices=['pending', 'published', 'rejected', 'draft'],
        required=False,
    )

    def validate(self, attrs):
        sid = attrs.get('id') or attrs.get('story_id')
        if not sid:
            raise serializers.ValidationError({'id': 'Story id is required'})
        attrs['story_id'] = sid
        status = attrs.get('status')
        action = attrs.get('action') or 'approve'
        if status:
            attrs['target_status'] = status
        elif action == 'reject':
            attrs['target_status'] = 'rejected'
        elif action in ('approve', 'publish'):
            attrs['target_status'] = 'published'
        else:
            attrs['target_status'] = 'published'
        return attrs


class BulkApproveSerializer(serializers.Serializer):
    ids = serializers.ListField(child=serializers.IntegerField(), min_length=1)
    action = serializers.ChoiceField(
        choices=['approve', 'reject', 'publish'],
        required=False,
        default='approve',
    )
    status = serializers.ChoiceField(
        choices=['pending', 'published', 'rejected', 'draft'],
        required=False,
    )


class StoryUpdateSerializer(serializers.ModelSerializer):
    class Meta:
        model = Story
        fields = (
            'title', 'subhead', 'byline', 'body', 'status', 'category', 'media_urls', 'location', 'city',
            'country', 'language', 'source', 'summary', 'truth_index', 'truth_rationale', 'story_format',
            'publish_targets', 'tags', 'translations',
        )
        extra_kwargs = {
            'title': {'required': False},
            'body': {'required': False},
            'status': {'required': False},
            'category': {'required': False},
        }

    def validate_category(self, value):
        if value is None:
            return value
        cat = value.strip().lower()[:50]
        valid = {c[0] for c in Story.CATEGORY_CHOICES}
        if cat not in valid:
            raise serializers.ValidationError(f'Invalid category. Choose one of: {", ".join(sorted(valid))}')
        return cat

    def validate_status(self, value):
        valid = {s.value for s in Story.Status}
        if value not in valid:
            raise serializers.ValidationError(f'Status must be one of: {", ".join(sorted(valid))}')
        return value

    def validate_language(self, value):
        return clean_language(value)

    def validate_story_format(self, value):
        fmt = (value or 'news').strip().lower()
        return fmt if fmt in dict(Story.FORMAT_CHOICES) else 'news'

    def validate_publish_targets(self, value):
        return clean_targets(value)

    def validate_tags(self, value):
        return clean_tags(value)

    def validate_translations(self, value):
        return clean_translations(value)


class EditionSerializer(serializers.ModelSerializer):
    class Meta:
        model = Edition
        fields = (
            'id', 'edition_date', 'headline', 'story_ids', 'released', 'released_at', 'created_at', 'updated_at',
        )
        read_only_fields = ('id', 'released', 'released_at', 'created_at', 'updated_at')


class EditionReleaseSerializer(serializers.Serializer):
    headline = serializers.CharField(max_length=500, required=False, allow_blank=True)
    story_ids = serializers.ListField(child=serializers.IntegerField(), required=False, allow_empty=True)
    edition_date = serializers.DateField(required=False)


class ReleaseTaskSerializer(serializers.ModelSerializer):
    class Meta:
        model = ReleaseTask
        fields = ('id', 'title', 'completed', 'sort_order', 'created_at', 'updated_at')
        read_only_fields = ('id', 'created_at', 'updated_at')


class AuthRegisterSerializer(serializers.Serializer):
    username = serializers.CharField(max_length=150)
    email = serializers.EmailField()
    password = serializers.CharField(min_length=6, write_only=True)
    first_name = serializers.CharField(max_length=150, required=False, allow_blank=True, default='')
    last_name = serializers.CharField(max_length=150, required=False, allow_blank=True, default='')


class AuthLoginSerializer(serializers.Serializer):
    username = serializers.CharField()
    password = serializers.CharField(write_only=True)


class NewsSourceSerializer(serializers.ModelSerializer):
    class Meta:
        model = NewsSource
        fields = (
            'id', 'slug', 'name', 'description', 'feed_url', 'category', 'region',
            'language', 'icon', 'enabled', 'auto_publish', 'sort_order',
            'last_fetched_at', 'last_error', 'created_at', 'updated_at',
        )
        read_only_fields = ('id', 'last_fetched_at', 'last_error', 'created_at', 'updated_at')


class RssIngestSerializer(serializers.Serializer):
    slug = serializers.SlugField(required=False, allow_blank=True)
    all = serializers.BooleanField(required=False, default=False)
    limit_per_feed = serializers.IntegerField(required=False, default=20, min_value=1, max_value=50)
    seed_defaults = serializers.BooleanField(required=False, default=False)

    def validate(self, attrs):
        if not attrs.get('slug') and not attrs.get('all') and not attrs.get('seed_defaults'):
            raise serializers.ValidationError('Provide slug, all=true, or seed_defaults=true')
        return attrs


class MaterialSerializer(serializers.ModelSerializer):
    class Meta:
        model = Material
        fields = '__all__'


class UnitSerializer(serializers.ModelSerializer):
    class Meta:
        model = Unit
        fields = '__all__'


class ProjectSerializer(serializers.ModelSerializer):
    class Meta:
        model = Project
        fields = '__all__'
        read_only_fields = ('created_at', 'updated_at', 'last_synced_at')


class ProjectFullSerializer(serializers.ModelSerializer):
    floor_plan_rooms = serializers.JSONField(required=False)
    estimate_snapshot = serializers.JSONField(required=False)
    project_todos = serializers.JSONField(required=False)
    client_uuid = serializers.CharField(required=False, allow_blank=True)

    class Meta:
        model = Project
        fields = '__all__'
        read_only_fields = ('created_at', 'updated_at', 'last_synced_at')

    def update(self, instance, validated_data):
        for key in ('floor_plan_rooms', 'estimate_snapshot', 'project_todos'):
            if key in validated_data:
                setattr(instance, key, validated_data.pop(key))
        return super().update(instance, validated_data)


class ProjectPatchSerializer(serializers.Serializer):
    section = serializers.ChoiceField(choices=['project', 'floor_plan', 'estimate', 'todos'])
    data = serializers.JSONField()


class MobileEstimateSerializer(serializers.Serializer):
    region = serializers.CharField(max_length=50)
    area_sqft = serializers.FloatField(min_value=10, max_value=50000)
    quality = serializers.ChoiceField(
        choices=['basic', 'standard', 'premium', 'luxury'], required=False, default='standard',
    )
    floors = serializers.IntegerField(min_value=1, max_value=60, required=False, default=1)
    bathrooms = serializers.IntegerField(min_value=0, max_value=20, required=False, default=2)


class FloorPlanSaveSerializer(serializers.Serializer):
    project_id = serializers.IntegerField(required=False)
    title = serializers.CharField(max_length=200, required=False, allow_blank=True)
    rooms_json = serializers.JSONField()


class BOQItemSerializer(serializers.ModelSerializer):
    class Meta:
        model = BOQItem
        fields = '__all__'
        read_only_fields = ('amount',)


class ReferenceItemSerializer(serializers.ModelSerializer):
    class Meta:
        model = ReferenceItem
        fields = '__all__'


class CostIndexSerializer(serializers.ModelSerializer):
    class Meta:
        model = CostIndex
        fields = '__all__'


class GalleryItemSerializer(serializers.ModelSerializer):
    class Meta:
        model = GalleryItem
        fields = '__all__'
        read_only_fields = ('created_at',)


class PhaseSerializer(serializers.ModelSerializer):
    class Meta:
        model = Phase
        fields = '__all__'


class EstimateSerializer(serializers.ModelSerializer):
    class Meta:
        model = Estimate
        fields = '__all__'
        read_only_fields = ('amount', 'created_at')


class FloorPlanSerializer(serializers.ModelSerializer):
    class Meta:
        model = FloorPlan
        fields = '__all__'
        read_only_fields = ('created_at',)


class ContractorSerializer(serializers.ModelSerializer):
    class Meta:
        model = Contractor
        fields = '__all__'


class PreferenceSerializer(serializers.ModelSerializer):
    class Meta:
        model = Preference
        fields = '__all__'
        read_only_fields = ('created_at', 'updated_at')


class UnitConvertSerializer(serializers.Serializer):
    value = serializers.FloatField()
    from_unit = serializers.CharField(max_length=50)
    to_unit = serializers.CharField(max_length=50)


class BulkAnalyzeGallerySerializer(serializers.Serializer):
    image_ids = serializers.ListField(child=serializers.IntegerField())


class ConcreteSlabSerializer(serializers.Serializer):
    length = serializers.FloatField(min_value=0.1)
    width = serializers.FloatField(min_value=0.1)
    thickness = serializers.FloatField(min_value=1, help_text='Thickness in inches')

class ConcreteCylinderSerializer(serializers.Serializer):
    radius = serializers.FloatField(min_value=0.1)
    height = serializers.FloatField(min_value=0.1)

class ConcreteFootingSerializer(serializers.Serializer):
    length = serializers.FloatField(min_value=0.1)
    width = serializers.FloatField(min_value=0.1)
    depth = serializers.FloatField(min_value=0.1)

class LumberBoardFeetSerializer(serializers.Serializer):
    thickness = serializers.FloatField(min_value=0.1, help_text='Inches')
    width = serializers.FloatField(min_value=0.1, help_text='Inches')
    length = serializers.FloatField(min_value=0.1, help_text='Feet')
    pieces = serializers.IntegerField(min_value=1, default=1)

class LumberLinearFeetSerializer(serializers.Serializer):
    board_feet = serializers.FloatField(min_value=0.1)
    thickness = serializers.FloatField(min_value=0.1, help_text='Inches')
    width = serializers.FloatField(min_value=0.1, help_text='Inches')

class RoofPitchSerializer(serializers.Serializer):
    rise = serializers.FloatField(min_value=0.1, help_text='Rise in inches')
    run = serializers.FloatField(min_value=0.1, default=12, help_text='Run in inches')

class RoofAreaSerializer(serializers.Serializer):
    building_length = serializers.FloatField(min_value=0.1)
    building_width = serializers.FloatField(min_value=0.1)
    roof_pitch_rise = serializers.FloatField(min_value=0.1)
    roof_pitch_run = serializers.FloatField(min_value=0.1, default=12)
    overhang_ft = serializers.FloatField(default=1, min_value=0)

class DrywallSerializer(serializers.Serializer):
    room_length = serializers.FloatField(min_value=0.1)
    room_width = serializers.FloatField(min_value=0.1)
    ceiling_height = serializers.FloatField(min_value=0.1)
    doors = serializers.IntegerField(default=1, min_value=0)
    windows = serializers.IntegerField(default=2, min_value=0)

class RebarWeightSerializer(serializers.Serializer):
    diameter = serializers.FloatField(min_value=0.1, help_text='Diameter in inches')
    length = serializers.FloatField(min_value=0.1, help_text='Length in feet')
    pieces = serializers.IntegerField(default=1, min_value=1)

class RebarSpacingSerializer(serializers.Serializer):
    length = serializers.FloatField(min_value=0.1, help_text='Slab length in feet')
    bar_diameter = serializers.FloatField(min_value=0.1, help_text='Bar diameter in inches')
    spacing = serializers.FloatField(min_value=0.1, help_text='Spacing in inches')
    layers = serializers.IntegerField(default=1, min_value=1)

class PaintSerializer(serializers.Serializer):
    length = serializers.FloatField(min_value=0.1)
    width = serializers.FloatField(min_value=0.1)
    ceiling_height = serializers.FloatField(min_value=0.1)
    doors = serializers.IntegerField(default=1, min_value=0)
    windows = serializers.IntegerField(default=2, min_value=0)
    coats = serializers.IntegerField(default=2, min_value=1)
    include_ceiling = serializers.BooleanField(default=True)

class StairSerializer(serializers.Serializer):
    total_rise = serializers.FloatField(min_value=1, help_text='Total rise in inches')
    desired_rise = serializers.FloatField(default=7, help_text='Desired rise per step in inches')
    tread_depth = serializers.FloatField(default=11, help_text='Tread depth in inches')

class AreaRectangleSerializer(serializers.Serializer):
    length = serializers.FloatField(min_value=0.1)
    width = serializers.FloatField(min_value=0.1)

class AreaCircleSerializer(serializers.Serializer):
    radius = serializers.FloatField(min_value=0.1)

class AreaTriangleSerializer(serializers.Serializer):
    base = serializers.FloatField(min_value=0.1)
    height = serializers.FloatField(min_value=0.1)

class AreaTrapezoidSerializer(serializers.Serializer):
    base1 = serializers.FloatField(min_value=0.1)
    base2 = serializers.FloatField(min_value=0.1)
    height = serializers.FloatField(min_value=0.1)
