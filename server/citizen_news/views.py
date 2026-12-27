import logging
import io, os
from datetime import datetime, time, timedelta
from django.conf import settings as dj_settings
from django.core.cache import cache
from django.db.models import Case, IntegerField, Q, Value, When
from django.http import FileResponse, HttpResponse
from django.shortcuts import redirect
from django.utils import timezone
from reportlab.lib.pagesizes import letter
from reportlab.pdfgen import canvas
from rest_framework import status
from rest_framework.decorators import api_view, permission_classes, throttle_classes
from rest_framework.exceptions import NotFound
from rest_framework.permissions import AllowAny
from rest_framework.response import Response
from .build_info import get_public_git_sha
from .copilot import REGION_META, build_plan, validate_copilot_params
from . import calculators, exports
from .errors import structured_error
from .models import (
    Story, Material, Unit, Project, BOQItem, ReferenceItem,
    CostIndex, GalleryItem, Phase, Estimate, FloorPlan, Contractor, Preference,
)
from .serializers import (
    StoryDetailSerializer, StoryListSerializer, StorySubmitSerializer, StoryUpdateSerializer,
    AnalyzeTextSerializer,
    MaterialSerializer, UnitSerializer, ProjectSerializer, BOQItemSerializer,
    ReferenceItemSerializer, CostIndexSerializer, GalleryItemSerializer,
    PhaseSerializer, EstimateSerializer, FloorPlanSerializer, ContractorSerializer,
    PreferenceSerializer, UnitConvertSerializer,
    ConcreteSlabSerializer, ConcreteCylinderSerializer, ConcreteFootingSerializer,
    LumberBoardFeetSerializer, LumberLinearFeetSerializer,
    RoofPitchSerializer, RoofAreaSerializer,
    DrywallSerializer,
    RebarWeightSerializer, RebarSpacingSerializer,
    PaintSerializer, StairSerializer,
    AreaRectangleSerializer, AreaCircleSerializer, AreaTriangleSerializer, AreaTrapezoidSerializer,
)
from .services import apply_truth_to_story, should_auto_publish_local_citizen
from .ai_module import analyze_story_content
from .story_fields import normalize_truth_index, is_editor, can_manage_story
from .throttling import CopilotRateThrottle

logger = logging.getLogger(__name__)

APP_VERSION = (os.environ.get('DJANGO_APP_VERSION') or '0.2.7').strip()
COPILOT_CACHE_TTL = int(os.environ.get('COPILOT_CACHE_TTL', '300'))

def _runtime_env() -> str:
    if os.environ.get('DJANGO_DEBUG', '').lower() in ('1', 'true', 'yes'):
        return 'dev'
    return (os.environ.get('DJANGO_ENV') or 'prod').strip() or 'prod'

def _db_ok() -> bool:
    try:
        Story.objects.exists()
        return True
    except Exception:
        return False

def _cache_ok() -> tuple[bool, str | None]:
    try:
        cache.set('__health_probe', '1', timeout=5)
        ok = cache.get('__health_probe') == '1'
        cache.delete('__health_probe')
        return ok, None
    except Exception as exc:
        return False, str(exc)

def _public_cache_mode() -> str:
    b = dj_settings.CACHES['default']['BACKEND']
    if 'LocMem' in b: return 'locmem'
    if 'DatabaseCache' in b: return 'database'
    if 'Redis' in b: return 'redis'
    if 'Memcached' in b: return 'memcached'
    return 'other'

def _copilot_cache_key_v1(params: dict) -> str:
    return 'copilot_plan:v1:{}:{}:{}:{}'.format(params['region'], params['area'], params['baths'], params['floors'])

@api_view(['GET', 'HEAD'])
@permission_classes([AllowAny])
def api_index(request):
    return Response({
        'api_version': 'v1', 'service': 'combined-api',
        'endpoints': {
            'health': '/api/health/', 'version': '/api/version/', 'config': '/api/config/',
            'copilot_plan': '/api/copilot-plan/', 'status': '/api/status/',
            'story_status': '/api/v1/status/', 'stats_truth': '/api/v1/stats/truth/',
            'submit': '/api/submit/', 'news': '/api/news/', 'news_my': '/api/v1/news/my/',
            'search': '/api/search?q=', 'approve': '/api/v1/approve/', 'bulk_approve': '/api/v1/bulk-approve/',
            'generate_pdf': '/api/generate-pdf/', 'pdf_latest': '/api/v1/pdf/latest/',
            'edition_today': '/api/v1/edition/today/', 'editions': '/api/v1/editions/',
            'edition_release': '/api/v1/edition/release/', 'media_upload': '/api/v1/media/upload/',
            'tasks': '/api/v1/tasks/', 'auth_register': '/api/v1/auth/register/',
            'auth_login': '/api/v1/auth/login/', 'users_me': '/api/v1/users/me/',
            'users_me_settings': '/api/v1/users/me/settings/',
            'news_sources': '/api/v1/news-sources/', 'rss_ingest': '/api/v1/rss/ingest/',
            'story_detail': '/api/stories/<id>/', 'story_analyze': '/api/v1/stories/<id>/analyze/',
            'analyze': '/api/v1/analyze/',
            'retina': '/api/retina/', 'urine': '/api/urine/',
        },
        'buildsmart': {
            'regions': '/api/regions/', 'materials': '/api/materials/', 'materials_search': '/api/materials/search/',
            'units': '/api/units/', 'convert': '/api/convert/',
            'projects': '/api/projects/', 'projects_create': '/api/projects/create/',
            'boq': '/api/boq/', 'reference': '/api/reference/', 'cost_index': '/api/cost-index/',
            'gallery': '/api/gallery/', 'gallery_images': '/api/gallery/images/',
            'phases': '/api/phases/', 'estimate': '/api/estimate/',
            'floor_plans': '/api/floor-plans/', 'dashboard': '/api/dashboard/',
            'contractors': '/api/contractors/', 'preferences': '/api/preferences/',
        },
        'versioned_aliases': {'prefix': '/api/v1/'},
    })

@api_view(['GET', 'HEAD'])
@permission_classes([AllowAny])
def api_version(request):
    return Response({
        'version': APP_VERSION, 'git': get_public_git_sha(),
        'api_version': 'v1', 'service': 'combined-api',
        'time': timezone.now().isoformat(), 'env': _runtime_env(),
    })

@api_view(['GET', 'HEAD'])
@permission_classes([AllowAny])
def api_public_config(request):
    throttle = (dj_settings.REST_FRAMEWORK.get('DEFAULT_THROTTLE_RATES', {}) or {}).get('copilot', '60/minute')
    return Response({
        'api_version': 'v1', 'supported_regions': sorted(REGION_META.keys()),
        'limits': {'area_sqft': {'min': 10, 'max': 50_000}, 'baths': {'min': 0, 'max': 20}, 'floors': {'min': 1, 'max': 60}},
        'copilot_cache_ttl_seconds': COPILOT_CACHE_TTL,
        'copilot_throttle': throttle, 'cache_mode': _public_cache_mode(),
    })

@api_view(['GET', 'HEAD'])
@permission_classes([AllowAny])
def health(request):
    db_ok = _db_ok()
    cache_ok, cache_err = _cache_ok()
    overall = 'ok' if db_ok and cache_ok else 'degraded'
    features = [
        'citizen_news',
        'buildsmart',
        'retina_analysis',
        'urine_analysis',
        'garagesale',
        'garagesale_ai',
    ]
    payload = {
        'status': overall, 'service': 'combined-api', 'api_version': 'v1',
        'git': get_public_git_sha(), 'time': timezone.now().isoformat(), 'env': _runtime_env(),
        'db': {'ok': db_ok, 'engine': dj_settings.DATABASES['default']['ENGINE'].split('.')[-1]},
        'cache': {'ok': cache_ok, 'mode': _public_cache_mode(), 'error': cache_err},
        'features': features,
        'garagesale_ai': {
            'ok': True,
            'requires_user_api_key': False,
            'paths': [
                '/api/v1/garagesale/ai/status/',
                '/api/v1/garagesale/ai/generate/',
                '/api/v1/garagesale/ai/chat/completions/',
            ],
        },
    }
    if getattr(dj_settings, 'AI_SCHEDULE_ENABLED', False):
        features.append('ai_schedule')
        payload['ai_schedule'] = {
            'ok': True,
            'paths': ['/api/ai-schedule/', '/aiScheduleApp/', '/scheduleapp/shiftdetailsinput/'],
        }
    else:
        payload['ai_schedule'] = {'ok': False, 'enabled': False, 'reason': 'disabled — use Doctor Schedule API :8000'}
    return Response(payload)

@api_view(['GET', 'HEAD'])
@permission_classes([AllowAny])
def api_status(request):
    db_ok = _db_ok()
    cache_ok, cache_err = _cache_ok()
    return Response({
        'status': 'healthy' if db_ok and cache_ok else 'degraded',
        'database': dj_settings.DATABASES['default']['ENGINE'].split('.')[-1], 'database_ok': db_ok,
        'cache_ok': cache_ok, 'cache_error': cache_err,
        'time': timezone.now().isoformat(), 'git': get_public_git_sha(), 'env': _runtime_env(),
    })

@api_view(['GET', 'HEAD', 'POST'])
@throttle_classes([CopilotRateThrottle])
@permission_classes([AllowAny])
def copilot_plan(request):
    if request.method == 'POST':
        from .mobile_sync import _copilot_plan_from_body
        body, err = _copilot_plan_from_body(request.data if isinstance(request.data, dict) else {})
        if err:
            return Response(err, status=status.HTTP_400_BAD_REQUEST)
        return Response(body)
    region = request.query_params.get('region')
    area = request.query_params.get('area')
    baths = request.query_params.get('baths')
    floors = request.query_params.get('floors')
    params, err = validate_copilot_params(region, area, baths, floors)
    if err:
        return Response(err, status=status.HTTP_400_BAD_REQUEST)
    cache_key = _copilot_cache_key_v1(params)
    cached = cache.get(cache_key)
    if cached is not None:
        body = dict(cached)
        body['cached'] = True
        return Response(body)
    plan = build_plan(params)
    body = {'api_version': 'v1', 'kind': 'copilot_plan', 'cached': False, 'plan': plan}
    cache.set(cache_key, body, timeout=COPILOT_CACHE_TTL)
    return Response(body)

@api_view(['POST'])
@permission_classes([AllowAny])
def submit_story(request):
    ser = StorySubmitSerializer(data=request.data)
    if not ser.is_valid():
        return structured_error('Bad request', 'bad_request', details=ser.errors, status=status.HTTP_400_BAD_REQUEST)
    d = ser.validated_data
    story_format = d.get('story_format') or 'news'
    targets = d.get('publish_targets') or ['online']
    if story_format == 'blog' and 'blog' not in targets:
        targets = [*targets, 'blog']
    story = Story(
        title=d['title'], body=d['body'], category=d.get('category') or 'local',
        subhead=(d.get('subhead') or '')[:300], byline=(d.get('byline') or '')[:200],
        story_format=story_format, publish_targets=targets,
        tags=d.get('tags') or [], translations=d.get('translations') or {},
        media_urls=d.get('media_urls') or [], location=d.get('location') or '',
        city=(d.get('city') or '')[:100], country=(d.get('country') or '')[:100],
        language=(d.get('language') or 'en')[:32], source=(d.get('source') or 'citizen_app')[:200],
        status=Story.Status.PENDING, is_external=False,
    )
    if request.user and request.user.is_authenticated:
        story.author = request.user
        if not story.byline:
            story.byline = (request.user.get_full_name() or request.user.username)[:200]
    apply_truth_to_story(story, use_ai=True)
    if should_auto_publish_local_citizen(story):
        story.status = Story.Status.PUBLISHED
    try:
        story.save()
    except Exception as exc:
        logger.exception('submit_story failed: %s', exc)
        hint = str(exc)
        if 'category' in hint or 'author' in hint or 'does not exist' in hint:
            hint = 'Database schema out of date — run: python manage.py migrate citizen_news'
        return structured_error(
            'Internal server error', 'server_error',
            details={'hint': hint[:200]}, status=status.HTTP_500_INTERNAL_SERVER_ERROR,
        )
    return Response(StoryDetailSerializer(story).data, status=status.HTTP_201_CREATED)

def _filter_story_queryset(qs, request):
    cat = (request.query_params.get('category') or '').strip().lower()
    if cat:
        qs = qs.filter(category=cat)
    city = (request.query_params.get('city') or '').strip()
    if city:
        qs = qs.filter(city__icontains=city)
    country = (request.query_params.get('country') or '').strip()
    if country:
        qs = qs.filter(country__icontains=country)
    language = (request.query_params.get('language') or '').strip().lower()
    if language:
        qs = qs.filter(Q(language__iexact=language) | Q(translations__has_key=language))
    target = (request.query_params.get('target') or '').strip().lower()
    if target == 'online':
        qs = qs.filter(Q(publish_targets__icontains='"online"') | Q(publish_targets=[]))
    elif target in Story.PUBLISH_TARGETS:
        qs = qs.filter(publish_targets__icontains=f'"{target}"')
    fmt = (request.query_params.get('format') or '').strip().lower()
    if fmt in dict(Story.FORMAT_CHOICES):
        qs = qs.filter(story_format=fmt)
    origin = (request.query_params.get('origin') or '').strip().lower()
    wire = Q(is_external=True) | Q(source__startswith='rss:')
    if origin == 'citizen':
        qs = qs.exclude(wire)
    elif origin in ('wire', 'rss'):
        qs = qs.filter(wire)
    try:
        max_age = int(request.query_params.get('max_age_days', '0'))
    except ValueError:
        max_age = 0
    if max_age > 0:
        cutoff = timezone.now() - timedelta(days=min(max_age, 365))
        qs = qs.filter(
            Q(published_at__gte=cutoff) | Q(published_at__isnull=True, created_at__gte=cutoff),
        )
    return qs


@api_view(['GET', 'HEAD'])
@permission_classes([AllowAny])
def list_news(request):
    qs = Story.objects.all()
    st = request.query_params.get('status')
    if st in (s.value for s in Story.Status):
        qs = qs.filter(status=st)
        if st != Story.Status.PUBLISHED and not is_editor(request.user):
            # Unreviewed stories are only visible to editors and their own reporter.
            uid = request.user.id if request.user and request.user.is_authenticated else None
            qs = qs.filter(author_id=uid) if uid else qs.none()
    else:
        qs = qs.filter(status=Story.Status.PUBLISHED)
    qs = _filter_story_queryset(qs, request)
    # Reporter stories stay ahead of the much larger RSS import so a page of
    # results is not only wire copy.
    qs = qs.annotate(
        _feed_rank=Case(
            When(Q(is_external=True) | Q(source__startswith='rss:'), then=Value(1)),
            default=Value(0),
            output_field=IntegerField(),
        ),
    ).order_by('_feed_rank', '-published_at', '-created_at')
    try:
        limit = min(int(request.query_params.get('limit', '20')), 100)
    except ValueError:
        limit = 20
    try:
        offset = max(int(request.query_params.get('offset', '0')), 0)
    except ValueError:
        offset = 0
    total = qs.count()
    rows = qs[offset:offset + limit]
    return Response({'count': total, 'limit': limit, 'offset': offset, 'results': StoryListSerializer(rows, many=True).data})

@api_view(['GET', 'HEAD'])
@permission_classes([AllowAny])
def search_stories(request):
    q = (request.query_params.get('q') or '').strip()
    if not q:
        return structured_error('Bad request', 'bad_request', details={'q': 'required'}, status=status.HTTP_400_BAD_REQUEST)
    qs = Story.objects.filter(Q(title__icontains=q) | Q(body__icontains=q), status=Story.Status.PUBLISHED)[:50]
    return Response({'q': q, 'results': StoryListSerializer(qs, many=True).data})

@api_view(['GET', 'HEAD'])
@permission_classes([AllowAny])
def generate_pdf(request):
    day = timezone.now().date()
    start = timezone.make_aware(datetime.combine(day, time.min))
    end = start + timedelta(days=1)
    citizen = list(Story.objects.filter(
        status=Story.Status.PUBLISHED, truth_index__gte=0.7, is_external=False,
    ).exclude(source__startswith='rss:').order_by('-truth_index', '-published_at')[:40])
    wire = list(Story.objects.filter(
        status=Story.Status.PUBLISHED, truth_index__gte=0.7,
        published_at__gte=start, published_at__lt=end,
    ).filter(Q(is_external=True) | Q(source__startswith='rss:')).order_by('-truth_index')[:12])
    stories = citizen + wire
    buf = io.BytesIO()
    pdf = canvas.Canvas(buf, pagesize=letter)
    w, h = letter
    y = h - 50
    pdf.setFont('Helvetica-Bold', 14)
    pdf.drawString(50, y, f'Daily digest — {day.isoformat()} (truth ≥ 0.7)')
    y -= 30
    pdf.setFont('Helvetica', 10)
    if not stories:
        pdf.drawString(50, y, 'No qualifying stories for this date.')
    for s in stories:
        if y < 80:
            pdf.showPage()
            y = h - 50
            pdf.setFont('Helvetica', 10)
        pdf.drawString(50, y, f'[{s.truth_index}] {s.title[:90]}')
        y -= 14
    pdf.save()
    buf.seek(0)
    return FileResponse(buf, as_attachment=True, filename=f'citizen-news-digest-{day.isoformat()}.pdf', content_type='application/pdf')

@api_view(['POST'])
@permission_classes([AllowAny])
def analyze_text(request):
    """Score arbitrary title/body (Flutter RSS truth without saving a story)."""
    ser = AnalyzeTextSerializer(data=request.data)
    if not ser.is_valid():
        return structured_error('Bad request', 'bad_request', details=ser.errors, status=status.HTTP_400_BAD_REQUEST)
    d = ser.validated_data
    score, rationale, summary, model_version = analyze_story_content(
        d.get('title') or '',
        d['body'],
        category=d.get('category') or 'local',
        location=d.get('location') or '',
    )
    return Response({
        'api_version': 'v1',
        'truth_index': normalize_truth_index(score),
        'truth_rationale': rationale,
        'summary': summary,
        'model_version': model_version,
    })


@api_view(['POST'])
@permission_classes([AllowAny])
def analyze_story(request, pk: int):
    """Re-run AI Truth Index + summary (useful for RSS / legacy stories)."""
    try:
        story = Story.objects.get(pk=pk)
    except Story.DoesNotExist:
        raise NotFound('Story not found')
    apply_truth_to_story(story, use_ai=True)
    story.save()
    return Response(StoryDetailSerializer(story).data)


@api_view(['GET', 'PATCH', 'DELETE'])
@permission_classes([AllowAny])
def story_detail(request, pk: int):
    try:
        story = Story.objects.get(pk=pk)
    except Story.DoesNotExist:
        raise NotFound('Story not found')
    if request.method == 'GET':
        if story.status != Story.Status.PUBLISHED and not can_manage_story(request.user, story):
            raise NotFound('Story not found')
        return Response(StoryDetailSerializer(story).data)
    if not request.user or not request.user.is_authenticated:
        return structured_error('Unauthorized', 'unauthorized',
                                details={'detail': 'Sign in to edit or delete stories'},
                                status=status.HTTP_401_UNAUTHORIZED)
    if not can_manage_story(request.user, story):
        return structured_error('Forbidden', 'forbidden',
                                details={'detail': 'Only editors or the story author can change this story'},
                                status=status.HTTP_403_FORBIDDEN)
    if request.method == 'DELETE':
        story.delete()
        return Response(status=status.HTTP_204_NO_CONTENT)
    if 'status' in request.data and not is_editor(request.user) \
            and request.data.get('status') not in (Story.Status.DRAFT, Story.Status.PENDING):
        return structured_error('Forbidden', 'forbidden',
                                details={'status': 'Only editors can publish or reject stories'},
                                status=status.HTTP_403_FORBIDDEN)
    ser = StoryUpdateSerializer(story, data=request.data, partial=True)
    if not ser.is_valid():
        return structured_error('Bad request', 'bad_request', details=ser.errors, status=status.HTTP_400_BAD_REQUEST)
    story = ser.save()
    if story.status == Story.Status.PUBLISHED and story.published_at is None:
        story.published_at = timezone.now()
        story.save(update_fields=['published_at', 'updated_at'])
    elif story.status == Story.Status.REJECTED:
        story.published_at = None
        story.save(update_fields=['published_at', 'updated_at'])
    return Response(StoryDetailSerializer(story).data)


# ── BuildSmart Pro endpoints ──────────────────────────────────────────

@api_view(['GET', 'HEAD'])
@permission_classes([AllowAny])
def list_regions(request):
    return Response({
        'api_version': 'v1',
        'regions': {k: {'label': v['label'], 'risk_weight': v['risk_weight']} for k, v in REGION_META.items()},
    })


@api_view(['GET', 'HEAD'])
@permission_classes([AllowAny])
def list_materials(request):
    qs = Material.objects.all()
    category = request.query_params.get('category')
    if category:
        qs = qs.filter(category=category)
    region = request.query_params.get('region')
    if region:
        qs = qs.filter(region=region)
    return Response({'count': qs.count(), 'results': MaterialSerializer(qs, many=True).data})


@api_view(['GET', 'HEAD'])
@permission_classes([AllowAny])
def search_materials(request):
    q = (request.query_params.get('q') or '').strip()
    if not q:
        return structured_error('Bad request', 'bad_request', details={'q': 'required'}, status=status.HTTP_400_BAD_REQUEST)
    qs = Material.objects.filter(name__icontains=q)[:50]
    return Response({'q': q, 'results': MaterialSerializer(qs, many=True).data})


@api_view(['POST'])
@permission_classes([AllowAny])
def convert_units(request):
    ser = UnitConvertSerializer(data=request.data)
    if not ser.is_valid():
        return structured_error('Bad request', 'bad_request', details=ser.errors, status=status.HTTP_400_BAD_REQUEST)
    d = ser.validated_data
    from_unit = Unit.objects.filter(abbreviation__iexact=d['from_unit']).first()
    to_unit = Unit.objects.filter(abbreviation__iexact=d['to_unit']).first()
    if not from_unit or not to_unit:
        return structured_error('Bad request', 'unit_not_found',
                                details={'from_unit': 'unknown unit', 'to_unit': 'unknown unit'},
                                status=status.HTTP_400_BAD_REQUEST)
    if from_unit.category != to_unit.category:
        return structured_error('Bad request', 'unit_mismatch',
                                details={'error': f'Cannot convert {from_unit.category} to {to_unit.category}'},
                                status=status.HTTP_400_BAD_REQUEST)
    si_value = d['value'] * from_unit.to_si_factor
    result = si_value / to_unit.to_si_factor
    return Response({
        'input': {'value': d['value'], 'unit': d['from_unit']},
        'output': {'value': round(result, 6), 'unit': d['to_unit']},
        'category': from_unit.category,
    })


@api_view(['GET', 'HEAD'])
@permission_classes([AllowAny])
def list_units(request):
    qs = Unit.objects.all()
    category = request.query_params.get('category')
    if category:
        qs = qs.filter(category=category)
    return Response({'count': qs.count(), 'results': UnitSerializer(qs, many=True).data})


@api_view(['GET', 'HEAD'])
@permission_classes([AllowAny])
def list_projects(request):
    qs = Project.objects.all()
    status_param = request.query_params.get('status')
    if status_param:
        qs = qs.filter(status=status_param)
    return Response({'count': qs.count(), 'results': ProjectSerializer(qs, many=True).data})


@api_view(['POST'])
@permission_classes([AllowAny])
def create_project(request):
    ser = ProjectSerializer(data=request.data)
    if not ser.is_valid():
        return structured_error('Bad request', 'bad_request', details=ser.errors, status=status.HTTP_400_BAD_REQUEST)
    project = ser.save()
    return Response(ProjectSerializer(project).data, status=status.HTTP_201_CREATED)


@api_view(['GET'])
@permission_classes([AllowAny])
def project_detail(request, pk: int):
    try:
        project = Project.objects.get(pk=pk)
    except Project.DoesNotExist:
        return structured_error('Not found', 'not_found', status=status.HTTP_404_NOT_FOUND)
    return Response(ProjectSerializer(project).data)


@api_view(['PUT'])
@permission_classes([AllowAny])
def update_project(request, pk: int):
    try:
        project = Project.objects.get(pk=pk)
    except Project.DoesNotExist:
        return structured_error('Not found', 'not_found', status=status.HTTP_404_NOT_FOUND)
    ser = ProjectSerializer(project, data=request.data, partial=True)
    if not ser.is_valid():
        return structured_error('Bad request', 'bad_request', details=ser.errors, status=status.HTTP_400_BAD_REQUEST)
    ser.save()
    return Response(ProjectSerializer(project).data)


@api_view(['GET', 'HEAD'])
@permission_classes([AllowAny])
def list_boq(request):
    qs = BOQItem.objects.all()
    project_id = request.query_params.get('project')
    if project_id:
        qs = qs.filter(project_id=project_id)
    category = request.query_params.get('category')
    if category:
        qs = qs.filter(category=category)
    return Response({'count': qs.count(), 'results': BOQItemSerializer(qs, many=True).data})


@api_view(['GET', 'HEAD'])
@permission_classes([AllowAny])
def list_reference(request):
    qs = ReferenceItem.objects.all()
    category = request.query_params.get('category')
    if category:
        qs = qs.filter(category=category)
    search = request.query_params.get('q')
    if search:
        qs = qs.filter(title__icontains=search)
    return Response({'count': qs.count(), 'results': ReferenceItemSerializer(qs, many=True).data})


@api_view(['GET', 'HEAD'])
@permission_classes([AllowAny])
def list_cost_index(request):
    qs = CostIndex.objects.all()
    region = request.query_params.get('region')
    if region:
        qs = qs.filter(region=region)
    year = request.query_params.get('year')
    if year:
        qs = qs.filter(year=int(year))
    return Response({'count': qs.count(), 'results': CostIndexSerializer(qs, many=True).data})


@api_view(['GET', 'HEAD'])
@permission_classes([AllowAny])
def list_gallery(request):
    qs = GalleryItem.objects.all()
    category = request.query_params.get('category')
    if category:
        qs = qs.filter(category=category)
    return Response({'count': qs.count(), 'results': GalleryItemSerializer(qs, many=True).data})


@api_view(['POST'])
@permission_classes([AllowAny])
def create_gallery_item(request):
    ser = GalleryItemSerializer(data=request.data)
    if not ser.is_valid():
        return structured_error('Bad request', 'bad_request', details=ser.errors, status=status.HTTP_400_BAD_REQUEST)
    item = ser.save()
    return Response(GalleryItemSerializer(item).data, status=status.HTTP_201_CREATED)


@api_view(['GET', 'PUT', 'DELETE'])
@permission_classes([AllowAny])
def gallery_item_detail(request, pk: int):
    try:
        item = GalleryItem.objects.get(pk=pk)
    except GalleryItem.DoesNotExist:
        return structured_error('Not found', 'not_found', status=status.HTTP_404_NOT_FOUND)
    if request.method == 'GET':
        return Response(GalleryItemSerializer(item).data)
    if request.method == 'PUT':
        ser = GalleryItemSerializer(item, data=request.data, partial=True)
        if not ser.is_valid():
            return structured_error('Bad request', 'bad_request', details=ser.errors, status=status.HTTP_400_BAD_REQUEST)
        ser.save()
        return Response(GalleryItemSerializer(item).data)
    if request.method == 'DELETE':
        item.delete()
        return Response(status=status.HTTP_204_NO_CONTENT)


@api_view(['POST'])
@permission_classes([AllowAny])
def upload_gallery_images(request):
    files = request.FILES.getlist('images')
    if not files:
        return structured_error('Bad request', 'bad_request', details={'images': 'No files uploaded'}, status=status.HTTP_400_BAD_REQUEST)
    results = []
    for f in files:
        item = GalleryItem(title=f.name, image=f, description='', category=request.data.get('category', ''))
        item.save()
        results.append(GalleryItemSerializer(item).data)
    return Response({'count': len(results), 'results': results}, status=status.HTTP_201_CREATED)


@api_view(['GET', 'HEAD'])
@permission_classes([AllowAny])
def list_phases(request):
    qs = Phase.objects.all()
    return Response({'count': qs.count(), 'results': PhaseSerializer(qs, many=True).data})


@api_view(['GET'])
@permission_classes([AllowAny])
def phase_detail(request, pk: int):
    try:
        phase = Phase.objects.get(pk=pk)
    except Phase.DoesNotExist:
        return structured_error('Not found', 'not_found', status=status.HTTP_404_NOT_FOUND)
    return Response(PhaseSerializer(phase).data)


@api_view(['POST'])
@permission_classes([AllowAny])
def create_estimate(request):
    ser = EstimateSerializer(data=request.data)
    if not ser.is_valid():
        return structured_error('Bad request', 'bad_request', details=ser.errors, status=status.HTTP_400_BAD_REQUEST)
    estimate = ser.save()
    return Response(EstimateSerializer(estimate).data, status=status.HTTP_201_CREATED)


@api_view(['GET', 'HEAD'])
@permission_classes([AllowAny])
def list_floor_plans(request):
    qs = FloorPlan.objects.all()
    project_id = request.query_params.get('project')
    if project_id:
        qs = qs.filter(project_id=project_id)
    return Response({'count': qs.count(), 'results': FloorPlanSerializer(qs, many=True).data})


@api_view(['POST'])
@permission_classes([AllowAny])
def create_floor_plan(request):
    ser = FloorPlanSerializer(data=request.data)
    if not ser.is_valid():
        return structured_error('Bad request', 'bad_request', details=ser.errors, status=status.HTTP_400_BAD_REQUEST)
    fp = ser.save()
    if fp.project_id and request.data.get('rooms_json') is not None:
        fp.project.floor_plan_rooms = request.data['rooms_json']
        fp.project.save(update_fields=['floor_plan_rooms', 'updated_at'])
    return Response(FloorPlanSerializer(fp).data, status=status.HTTP_201_CREATED)


@api_view(['PUT', 'DELETE'])
@permission_classes([AllowAny])
def floor_plan_detail(request, pk: int):
    try:
        fp = FloorPlan.objects.get(pk=pk)
    except FloorPlan.DoesNotExist:
        return structured_error('Not found', 'not_found', status=status.HTTP_404_NOT_FOUND)
    if request.method == 'PUT':
        ser = FloorPlanSerializer(fp, data=request.data, partial=True)
        if not ser.is_valid():
            return structured_error('Bad request', 'bad_request', details=ser.errors, status=status.HTTP_400_BAD_REQUEST)
        ser.save()
        return Response(FloorPlanSerializer(fp).data)
    if request.method == 'DELETE':
        fp.delete()
        return Response(status=status.HTTP_204_NO_CONTENT)


@api_view(['GET', 'HEAD'])
@permission_classes([AllowAny])
def dashboard_stats(request):
    return Response({
        'projects': {'total': Project.objects.count(), 'planning': Project.objects.filter(status='planning').count(), 'in_progress': Project.objects.filter(status='in_progress').count(), 'completed': Project.objects.filter(status='completed').count()},
        'materials': {'total': Material.objects.count()},
        'gallery': {'total': GalleryItem.objects.count()},
        'contractors': {'total': Contractor.objects.count()},
        'cost_indices': {'total': CostIndex.objects.count()},
    })


@api_view(['GET', 'HEAD'])
@permission_classes([AllowAny])
def list_contractors(request):
    qs = Contractor.objects.all()
    region = request.query_params.get('region')
    if region:
        qs = qs.filter(region=region)
    specialty = request.query_params.get('specialty')
    if specialty:
        qs = qs.filter(specialty__icontains=specialty)
    return Response({'count': qs.count(), 'results': ContractorSerializer(qs, many=True).data})


@api_view(['GET', 'PUT'])
@permission_classes([AllowAny])
def preferences(request):
    key = request.query_params.get('key')
    user = request.user if request.user.is_authenticated else None
    if request.method == 'GET':
        if key:
            qs = Preference.objects.filter(key=key)
            if user:
                qs = qs.filter(user=user)
            else:
                qs = qs.filter(user__isnull=True)
            pref = qs.first()
            if not pref:
                return Response({'key': key, 'value': None})
            return Response({'key': pref.key, 'value': pref.value})
        qs = Preference.objects.all() if not user else Preference.objects.filter(user=user)
        return Response({'count': qs.count(), 'results': PreferenceSerializer(qs, many=True).data})
    if request.method == 'PUT':
        if not key:
            return structured_error('Bad request', 'bad_request', details={'key': 'required query param'}, status=status.HTTP_400_BAD_REQUEST)
        value = request.data.get('value')
        if value is None:
            return structured_error('Bad request', 'bad_request', details={'value': 'required in body'}, status=status.HTTP_400_BAD_REQUEST)
        pref, _ = Preference.objects.update_or_create(user=user, key=key, defaults={'value': value})
        return Response({'key': pref.key, 'value': pref.value})


# ── Construction Calculator endpoints ─────────────────────────────────

@api_view(['GET', 'HEAD'])
@permission_classes([AllowAny])
def calculator_index(request):
    return Response({
        'calculators': {
            'concrete_slab': 'POST /api/calculate/concrete/slab/',
            'concrete_cylinder': 'POST /api/calculate/concrete/cylinder/',
            'concrete_footing': 'POST /api/calculate/concrete/footing/',
            'lumber_board_feet': 'POST /api/calculate/lumber/board-feet/',
            'lumber_linear_feet': 'POST /api/calculate/lumber/linear-feet/',
            'roof_pitch': 'POST /api/calculate/roof/pitch/',
            'roof_area': 'POST /api/calculate/roof/area/',
            'drywall': 'POST /api/calculate/drywall/',
            'rebar_weight': 'POST /api/calculate/rebar/weight/',
            'rebar_spacing': 'POST /api/calculate/rebar/spacing/',
            'paint': 'POST /api/calculate/paint/',
            'stair': 'POST /api/calculate/stair/',
            'area_rectangle': 'POST /api/calculate/area/rectangle/',
            'area_circle': 'POST /api/calculate/area/circle/',
            'area_triangle': 'POST /api/calculate/area/triangle/',
            'area_trapezoid': 'POST /api/calculate/area/trapezoid/',
        },
    })


def _run_calculator(ser_class, calc_fn, request):
    ser = ser_class(data=request.data)
    if not ser.is_valid():
        return structured_error('Bad request', 'bad_request', details=ser.errors, status=status.HTTP_400_BAD_REQUEST)
    result = calc_fn(**ser.validated_data)
    return Response({'calculator': calc_fn.__name__.replace('calc_', ''), 'result': result})


@api_view(['POST'])
@permission_classes([AllowAny])
def calc_concrete_slab(request):
    return _run_calculator(ConcreteSlabSerializer, calculators.calc_concrete_slab, request)

@api_view(['POST'])
@permission_classes([AllowAny])
def calc_concrete_cylinder(request):
    return _run_calculator(ConcreteCylinderSerializer, calculators.calc_concrete_cylinder, request)

@api_view(['POST'])
@permission_classes([AllowAny])
def calc_concrete_footing(request):
    return _run_calculator(ConcreteFootingSerializer, calculators.calc_concrete_footing, request)

@api_view(['POST'])
@permission_classes([AllowAny])
def calc_lumber_board_feet(request):
    return _run_calculator(LumberBoardFeetSerializer, calculators.calc_lumber_board_feet, request)

@api_view(['POST'])
@permission_classes([AllowAny])
def calc_lumber_linear_feet(request):
    return _run_calculator(LumberLinearFeetSerializer, calculators.calc_lumber_linear_feet, request)

@api_view(['POST'])
@permission_classes([AllowAny])
def calc_roof_pitch(request):
    return _run_calculator(RoofPitchSerializer, calculators.calc_roof_pitch, request)

@api_view(['POST'])
@permission_classes([AllowAny])
def calc_roof_area(request):
    return _run_calculator(RoofAreaSerializer, calculators.calc_roof_area, request)

@api_view(['POST'])
@permission_classes([AllowAny])
def calc_drywall(request):
    return _run_calculator(DrywallSerializer, calculators.calc_drywall, request)

@api_view(['POST'])
@permission_classes([AllowAny])
def calc_rebar_weight(request):
    return _run_calculator(RebarWeightSerializer, calculators.calc_rebar_weight, request)

@api_view(['POST'])
@permission_classes([AllowAny])
def calc_rebar_spacing(request):
    return _run_calculator(RebarSpacingSerializer, calculators.calc_rebar_spacing, request)

@api_view(['POST'])
@permission_classes([AllowAny])
def calc_paint(request):
    return _run_calculator(PaintSerializer, calculators.calc_paint, request)

@api_view(['POST'])
@permission_classes([AllowAny])
def calc_stair(request):
    return _run_calculator(StairSerializer, calculators.calc_stair, request)

@api_view(['POST'])
@permission_classes([AllowAny])
def calc_area_rectangle(request):
    return _run_calculator(AreaRectangleSerializer, calculators.calc_area_rectangle, request)

@api_view(['POST'])
@permission_classes([AllowAny])
def calc_area_circle(request):
    return _run_calculator(AreaCircleSerializer, calculators.calc_area_circle, request)

@api_view(['POST'])
@permission_classes([AllowAny])
def calc_area_triangle(request):
    return _run_calculator(AreaTriangleSerializer, calculators.calc_area_triangle, request)

@api_view(['POST'])
@permission_classes([AllowAny])
def calc_area_trapezoid(request):
    return _run_calculator(AreaTrapezoidSerializer, calculators.calc_area_trapezoid, request)


# ── Import / Export endpoints ───────────────────────────────────────

@api_view(['GET', 'HEAD'])
@permission_classes([AllowAny])
def export_index(request):
    return Response({
        'excel': {
            'projects': 'POST /api/export/projects/xlsx/',
            'materials': 'POST /api/export/materials/xlsx/',
            'boq': 'POST /api/export/boq/xlsx/',
            'estimates': 'POST /api/export/estimates/xlsx/',
        },
        'pdf': {
            'estimate': 'POST /api/export/estimate/pdf/',
            'project_report': 'POST /api/export/project/<id>/report/pdf/',
        },
        'word': {
            'project_report': 'POST /api/export/project/<id>/report/docx/',
        },
        'import': {
            'xlsx': 'POST /api/import/xlsx/ (multipart: file + model_type)',
        },
    })


@api_view(['POST'])
@permission_classes([AllowAny])
def export_projects_xlsx(request):
    qs = Project.objects.all()
    buf = exports.export_projects_xlsx(list(qs))
    return HttpResponse(buf.getvalue(), content_type='application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
                        headers={'Content-Disposition': 'attachment; filename=projects.xlsx'})


@api_view(['POST'])
@permission_classes([AllowAny])
def export_materials_xlsx(request):
    qs = Material.objects.all()
    buf = exports.export_materials_xlsx(list(qs))
    return HttpResponse(buf.getvalue(), content_type='application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
                        headers={'Content-Disposition': 'attachment; filename=materials.xlsx'})


@api_view(['POST'])
@permission_classes([AllowAny])
def export_boq_xlsx(request):
    qs = BOQItem.objects.all()
    project_id = request.data.get('project')
    if project_id:
        qs = qs.filter(project_id=project_id)
    buf = exports.export_boq_xlsx(list(qs))
    return HttpResponse(buf.getvalue(), content_type='application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
                        headers={'Content-Disposition': 'attachment; filename=boq.xlsx'})


@api_view(['POST'])
@permission_classes([AllowAny])
def export_estimates_xlsx(request):
    qs = Estimate.objects.all()
    project_id = request.data.get('project')
    if project_id:
        qs = qs.filter(project_id=project_id)
    buf = exports.export_estimates_xlsx(list(qs))
    return HttpResponse(buf.getvalue(), content_type='application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
                        headers={'Content-Disposition': 'attachment; filename=estimates.xlsx'})


@api_view(['POST'])
@permission_classes([AllowAny])
def export_estimate_pdf(request):
    estimate_id = request.data.get('estimate_id')
    if not estimate_id:
        return structured_error('Bad request', 'bad_request', details={'estimate_id': 'required'}, status=status.HTTP_400_BAD_REQUEST)
    try:
        estimate = Estimate.objects.get(pk=estimate_id)
    except Estimate.DoesNotExist:
        return structured_error('Not found', 'not_found', status=status.HTTP_404_NOT_FOUND)
    buf = exports.generate_estimate_pdf(estimate)
    return HttpResponse(buf.getvalue(), content_type='application/pdf',
                        headers={'Content-Disposition': f'inline; filename=estimate_{estimate_id}.pdf'})


@api_view(['POST'])
@permission_classes([AllowAny])
def export_project_report_pdf(request, pk: int):
    try:
        project = Project.objects.get(pk=pk)
    except Project.DoesNotExist:
        return structured_error('Not found', 'not_found', status=status.HTTP_404_NOT_FOUND)
    estimates = Estimate.objects.filter(project=project)
    boq_items = BOQItem.objects.filter(project=project)
    buf = exports.generate_project_report_pdf(project, list(estimates), list(boq_items))
    return HttpResponse(buf.getvalue(), content_type='application/pdf',
                        headers={'Content-Disposition': f'inline; filename=project_{pk}_report.pdf'})


@api_view(['POST'])
@permission_classes([AllowAny])
def export_project_report_docx(request, pk: int):
    try:
        project = Project.objects.get(pk=pk)
    except Project.DoesNotExist:
        return structured_error('Not found', 'not_found', status=status.HTTP_404_NOT_FOUND)
    estimates = Estimate.objects.filter(project=project)
    boq_items = BOQItem.objects.filter(project=project)
    buf = exports.generate_project_report_docx(project, list(estimates), list(boq_items))
    return HttpResponse(buf.getvalue(), content_type='application/vnd.openxmlformats-officedocument.wordprocessingml.document',
                        headers={'Content-Disposition': f'attachment; filename=project_{pk}_report.docx'})


@api_view(['POST'])
@permission_classes([AllowAny])
def import_xlsx(request):
    file = request.FILES.get('file')
    model_type = request.data.get('model_type', 'project')
    if not file:
        return structured_error('Bad request', 'bad_request', details={'file': 'required'}, status=status.HTTP_400_BAD_REQUEST)
    model_map = {
        'project': (Project, {'ID': 'id', 'Name': 'name', 'Location': 'location', 'Region': 'region',
                              'Area (sqft)': 'area_sqft', 'Bathrooms': 'bathrooms', 'Floors': 'floors', 'Status': 'status'}),
        'material': (Material, {'ID': 'id', 'Name': 'name', 'Category': 'category', 'Unit': 'unit',
                                'Unit Price': 'unit_price', 'Region': 'region'}),
    }
    if model_type not in model_map:
        return structured_error('Bad request', 'bad_request', details={'model_type': f'unsupported. Use: {", ".join(model_map)}'},
                                status=status.HTTP_400_BAD_REQUEST)
    model_class, field_map = model_map[model_type]
    created, errors = exports.import_from_xlsx(file.read(), model_class, field_map)
    return Response({'created': created, 'errors': errors, 'model_type': model_type})


# ── 3D Model endpoints ──────────────────────────────────────────────

@api_view(['POST'])
@permission_classes([AllowAny])
def upload_3d_model(request, pk: int):
    try:
        fp = FloorPlan.objects.get(pk=pk)
    except FloorPlan.DoesNotExist:
        return structured_error('Not found', 'not_found', status=status.HTTP_404_NOT_FOUND)
    file = request.FILES.get('model_3d')
    if not file:
        return structured_error('Bad request', 'bad_request', details={'model_3d': 'File required'}, status=status.HTTP_400_BAD_REQUEST)
    ext = file.name.lower().split('.')[-1] if '.' in file.name else ''
    if ext not in ('obj', 'gltf', 'glb', 'stl', 'fbx', '3ds'):
        return structured_error('Bad request', 'bad_request', details={'model_3d': f'Unsupported format: .{ext}. Use obj, gltf, glb, stl, fbx, 3ds'},
                                status=status.HTTP_400_BAD_REQUEST)
    fp.model_3d = file
    fp.save()
    return Response({'id': fp.id, 'model_3d': fp.model_3d.url if fp.model_3d else None}, status=status.HTTP_200_OK)


@api_view(['GET'])
@permission_classes([AllowAny])
def download_3d_model(request, pk: int):
    try:
        fp = FloorPlan.objects.get(pk=pk)
    except FloorPlan.DoesNotExist:
        return structured_error('Not found', 'not_found', status=status.HTTP_404_NOT_FOUND)
    if not fp.model_3d:
        return structured_error('Not found', 'not_found', details={'model_3d': 'No 3D model uploaded'}, status=status.HTTP_404_NOT_FOUND)
    return redirect(fp.model_3d.url)
