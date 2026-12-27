import io
import logging
import os
import uuid
from datetime import datetime, time, timedelta

from django.conf import settings as dj_settings
from django.contrib.auth import authenticate
from django.contrib.auth.models import User
from django.core.files.base import ContentFile
from django.db.models import Avg, Count, Q
from django.http import FileResponse
from django.utils import timezone
from reportlab.lib.pagesizes import letter
from reportlab.pdfgen import canvas
from rest_framework import status
from rest_framework.decorators import api_view, parser_classes, permission_classes
from rest_framework.exceptions import NotFound
from rest_framework.parsers import FormParser, MultiPartParser
from rest_framework.permissions import AllowAny, BasePermission, IsAuthenticated
from rest_framework.response import Response
from rest_framework_simplejwt.tokens import RefreshToken

from .ai_module import (
    ASSIST_ACTIONS, LANGUAGE_NAMES, AiUnavailable, language_name, transcribe_audio, translate_story_fields,
    writing_assist,
)
from .errors import structured_error
from .models import Edition, ReleaseTask, Story, UserSettings
from .story_fields import can_manage_story, clean_translations, is_editor
from .serializers import (
    AssistSerializer,
    AuthLoginSerializer,
    AuthRegisterSerializer,
    TranslateSerializer,
    BulkApproveSerializer,
    EditionReleaseSerializer,
    EditionSerializer,
    ReleaseTaskSerializer,
    StoryApproveSerializer,
    StoryDetailSerializer,
    StoryListSerializer,
    StoryUpdateSerializer,
    UserSerializer,
    UserSettingsPatchSerializer,
    user_settings_payload,
)

logger = logging.getLogger(__name__)

MEDIA_RULES = {
    # kind: (extensions, max bytes) — nginx caps request bodies at 50 MB.
    'image': (('.jpg', '.jpeg', '.png', '.webp', '.gif', '.heic'), 10 * 1024 * 1024),
    'audio': (('.mp3', '.m4a', '.aac', '.wav', '.ogg', '.oga', '.opus', '.amr'), 25 * 1024 * 1024),
    'video': (('.mp4', '.mov', '.m4v', '.webm', '.3gp', '.mkv'), 48 * 1024 * 1024),
}


def _media_kind(name: str, content_type: str) -> str | None:
    ext = os.path.splitext(name or '')[1].lower()
    if ext == '.webm' and (content_type or '').startswith('audio/'):
        return 'audio'
    for kind, (exts, _) in MEDIA_RULES.items():
        if ext in exts:
            return kind
    return None


class IsEditor(BasePermission):
    message = 'Editor role required'

    def has_permission(self, request, view):
        return is_editor(request.user)


def _normalize_truth(value: float | None) -> float | None:
    if value is None:
        return None
    return value / 100.0 if value > 1.0 else value


def _story_counts():
    qs = Story.objects.all()
    by_status = {row['status']: row['c'] for row in qs.values('status').annotate(c=Count('id'))}
    by_category = {
        row['category']: row['c']
        for row in qs.values('category').annotate(c=Count('id')).order_by('category')
    }
    return {
        'total': qs.count(),
        'published': by_status.get(Story.Status.PUBLISHED, 0),
        'pending': by_status.get(Story.Status.PENDING, 0),
        'draft': by_status.get(Story.Status.DRAFT, 0),
        'rejected': by_status.get(Story.Status.REJECTED, 0),
        'by_category': by_category,
    }


def _truth_stats():
    qs = Story.objects.exclude(truth_index__isnull=True)
    avg = qs.aggregate(avg=Avg('truth_index'))['avg']
    high = qs.filter(truth_index__gte=0.7).count()
    mid = qs.filter(truth_index__gte=0.4, truth_index__lt=0.7).count()
    low = qs.filter(truth_index__lt=0.4).count()
    return {
        'avg_truth': round(avg, 4) if avg is not None else None,
        'high_count': high,
        'mid_count': mid,
        'low_count': low,
        'total_scored': qs.count(),
    }


def _edition_stories(edition_date, story_ids=None):
    if story_ids:
        return list(Story.objects.filter(pk__in=story_ids, status=Story.Status.PUBLISHED).order_by('-truth_index'))
    day_start = timezone.make_aware(datetime.combine(edition_date, time.min))
    day_end = day_start + timedelta(days=1)
    citizen = list(
        Story.objects.filter(status=Story.Status.PUBLISHED, is_external=False)
        .exclude(source__startswith='rss:')
        .order_by('-published_at', '-created_at')[:30]
    )
    wire = list(
        Story.objects.filter(
            status=Story.Status.PUBLISHED,
            published_at__gte=day_start,
            published_at__lt=day_end,
        )
        .filter(Q(is_external=True) | Q(source__startswith='rss:'))
        .order_by('-truth_index')[:8]
    )
    return citizen + wire


def _build_pdf(stories, edition_date, headline=None):
    buf = io.BytesIO()
    pdf = canvas.Canvas(buf, pagesize=letter)
    w, h = letter
    y = h - 50
    title = headline or f'Citizen News — {edition_date.isoformat()}'
    pdf.setFont('Helvetica-Bold', 14)
    pdf.drawString(50, y, title[:90])
    y -= 30
    pdf.setFont('Helvetica', 10)
    if not stories:
        pdf.drawString(50, y, 'No stories in this edition.')
    for s in stories:
        if y < 80:
            pdf.showPage()
            y = h - 50
            pdf.setFont('Helvetica', 10)
        idx = s.truth_index if s.truth_index is not None else '-'
        pdf.drawString(50, y, f'[{idx}] {s.title[:90]}')
        y -= 14
        body_lines = (s.body or '')[:500].splitlines() or ['']
        for line in body_lines[:8]:
            if y < 60:
                pdf.showPage()
                y = h - 50
                pdf.setFont('Helvetica', 10)
            pdf.drawString(60, y, line[:100])
            y -= 12
        y -= 8
    pdf.save()
    buf.seek(0)
    return buf


def _media_url(request, path: str) -> str:
    return request.build_absolute_uri(path)


def _get_or_build_edition(edition_date):
    edition, _ = Edition.objects.get_or_create(edition_date=edition_date, defaults={'headline': ''})
    if not edition.story_ids:
        stories = _edition_stories(edition_date)
        edition.story_ids = [s.id for s in stories]
        if stories and not edition.headline:
            edition.headline = stories[0].title
        edition.save(update_fields=['story_ids', 'headline', 'updated_at'])
    return edition


@api_view(['GET', 'HEAD'])
@permission_classes([AllowAny])
def story_status(request):
    return Response({
        'api_version': 'v1',
        'time': timezone.now().isoformat(),
        **_story_counts(),
    })


@api_view(['GET', 'HEAD'])
@permission_classes([AllowAny])
def truth_stats(request):
    return Response({'api_version': 'v1', 'time': timezone.now().isoformat(), **_truth_stats()})


def _apply_story_status(story: Story, target_status: str) -> None:
    story.status = target_status
    if target_status == Story.Status.PUBLISHED:
        if story.published_at is None:
            story.published_at = timezone.now()
    elif target_status == Story.Status.REJECTED:
        story.published_at = None


@api_view(['POST'])
@permission_classes([IsEditor])
def approve_story(request):
    ser = StoryApproveSerializer(data=request.data)
    if not ser.is_valid():
        return structured_error('Bad request', 'bad_request', details=ser.errors, status=status.HTTP_400_BAD_REQUEST)
    d = ser.validated_data
    try:
        story = Story.objects.get(pk=d['story_id'])
    except Story.DoesNotExist:
        raise NotFound('Story not found')
    _apply_story_status(story, d['target_status'])
    story.save()
    return Response(StoryDetailSerializer(story).data)


@api_view(['POST'])
@permission_classes([IsEditor])
def reject_story(request):
    body = request.data if isinstance(request.data, dict) else {}
    payload = dict(body)
    payload.setdefault('action', 'reject')
    ser = StoryApproveSerializer(data=payload)
    if not ser.is_valid():
        return structured_error('Bad request', 'bad_request', details=ser.errors, status=status.HTTP_400_BAD_REQUEST)
    d = ser.validated_data
    try:
        story = Story.objects.get(pk=d['story_id'])
    except Story.DoesNotExist:
        raise NotFound('Story not found')
    _apply_story_status(story, Story.Status.REJECTED)
    story.save()
    return Response(StoryDetailSerializer(story).data)


@api_view(['POST'])
@permission_classes([IsEditor])
def bulk_approve_stories(request):
    ser = BulkApproveSerializer(data=request.data)
    if not ser.is_valid():
        return structured_error('Bad request', 'bad_request', details=ser.errors, status=status.HTTP_400_BAD_REQUEST)
    d = ser.validated_data
    ids = d['ids']
    if d.get('status'):
        target = d['status']
    elif d.get('action') == 'reject':
        target = Story.Status.REJECTED
    else:
        target = Story.Status.PUBLISHED
    updated = []
    for story in Story.objects.filter(pk__in=ids):
        _apply_story_status(story, target)
        story.save()
        updated.append(story.id)
    missing = [i for i in ids if i not in updated]
    label = 'rejected' if target == Story.Status.REJECTED else 'approved'
    return Response({label: updated, 'missing': missing, 'count': len(updated), 'status': target})


@api_view(['GET', 'HEAD'])
@permission_classes([AllowAny])
def edition_today(request):
    today = timezone.now().date()
    edition = _get_or_build_edition(today)
    return Response({
        'api_version': 'v1',
        'edition_date': edition.edition_date.isoformat(),
        'headline': edition.headline,
        'story_ids': edition.story_ids,
        'released': edition.released,
        'released_at': edition.released_at.isoformat() if edition.released_at else None,
    })


@api_view(['GET', 'HEAD'])
@permission_classes([AllowAny])
def list_editions(request):
    qs = Edition.objects.all()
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
    return Response({
        'count': total,
        'limit': limit,
        'offset': offset,
        'results': EditionSerializer(rows, many=True).data,
    })


@api_view(['POST'])
@permission_classes([IsEditor])
def release_edition(request):
    ser = EditionReleaseSerializer(data=request.data)
    if not ser.is_valid():
        return structured_error('Bad request', 'bad_request', details=ser.errors, status=status.HTTP_400_BAD_REQUEST)
    d = ser.validated_data
    edition_date = d.get('edition_date') or timezone.now().date()
    edition = _get_or_build_edition(edition_date)
    if d.get('headline'):
        edition.headline = d['headline']
    if d.get('story_ids') is not None:
        edition.story_ids = d['story_ids']
    stories = _edition_stories(edition_date, edition.story_ids)
    edition.story_ids = [s.id for s in stories]
    if stories and not edition.headline:
        edition.headline = stories[0].title
    pdf_buf = _build_pdf(stories, edition_date, edition.headline)
    pdf_name = f'newspaper-{edition_date.isoformat()}.pdf'
    edition.pdf_file.save(pdf_name, ContentFile(pdf_buf.read()), save=False)
    newspaper_path = os.path.join(dj_settings.MEDIA_ROOT, 'newspaper.pdf')
    os.makedirs(dj_settings.MEDIA_ROOT, exist_ok=True)
    pdf_buf.seek(0)
    with open(newspaper_path, 'wb') as f:
        f.write(pdf_buf.read())
    edition.released = True
    edition.released_at = timezone.now()
    edition.save()
    return Response({
        'api_version': 'v1',
        'edition': EditionSerializer(edition).data,
        'pdf_url': _media_url(request, f'{dj_settings.MEDIA_URL}newspaper.pdf'),
        'story_count': len(stories),
        'notified': True,
    })


@api_view(['GET', 'HEAD'])
@permission_classes([AllowAny])
def pdf_latest(request):
    edition = Edition.objects.filter(released=True).order_by('-edition_date').first()
    newspaper_path = os.path.join(dj_settings.MEDIA_ROOT, 'newspaper.pdf')
    if os.path.isfile(newspaper_path):
        pdf_url = _media_url(request, f'{dj_settings.MEDIA_URL}newspaper.pdf')
        edition_date = edition.edition_date.isoformat() if edition else timezone.now().date().isoformat()
    elif edition and edition.pdf_file:
        pdf_url = _media_url(request, edition.pdf_file.url)
        edition_date = edition.edition_date.isoformat()
    else:
        pdf_url = _media_url(request, '/api/v1/generate-pdf/')
        edition_date = timezone.now().date().isoformat()
    return Response({'api_version': 'v1', 'pdf_url': pdf_url, 'edition_date': edition_date})


@api_view(['GET', 'HEAD'])
@permission_classes([IsAuthenticated])
def my_news(request):
    qs = Story.objects.filter(author=request.user)
    st = request.query_params.get('status')
    if st in (s.value for s in Story.Status):
        qs = qs.filter(status=st)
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


def _store_upload(request):
    """Validate and save an uploaded story file. Returns (error_response, info_dict)."""
    uploaded = (request.FILES.get('file') or request.FILES.get('image')
                or request.FILES.get('audio') or request.FILES.get('video'))
    if not uploaded:
        return structured_error(
            'Bad request', 'bad_request', details={'file': 'No file uploaded (use field "file")'},
            status=status.HTTP_400_BAD_REQUEST,
        ), None
    ext = os.path.splitext(uploaded.name)[1].lower()
    kind = _media_kind(uploaded.name, getattr(uploaded, 'content_type', '') or '')
    if kind is None:
        allowed = ', '.join(e for exts, _ in MEDIA_RULES.values() for e in exts)
        return structured_error(
            'Bad request', 'bad_request',
            details={'file': f'Unsupported type. Allowed: {allowed}'},
            status=status.HTTP_400_BAD_REQUEST,
        ), None
    max_size = MEDIA_RULES[kind][1]
    if uploaded.size > max_size:
        return structured_error(
            'Bad request', 'bad_request',
            details={'file': f'{kind.title()} too large (max {max_size // (1024 * 1024)} MB)'},
            status=status.HTTP_400_BAD_REQUEST,
        ), None
    subdir = os.path.join('story_media', kind, timezone.now().strftime('%Y/%m'))
    dest_dir = os.path.join(dj_settings.MEDIA_ROOT, subdir)
    os.makedirs(dest_dir, exist_ok=True)
    filename = f'{uuid.uuid4().hex}{ext}'
    dest_path = os.path.join(dest_dir, filename)
    with open(dest_path, 'wb') as out:
        for chunk in uploaded.chunks():
            out.write(chunk)
    rel_url = f'{dj_settings.MEDIA_URL}{subdir}/{filename}'.replace('\\', '/')
    url = _media_url(request, rel_url)
    return None, {'url': url, 'media_type': kind, 'size': uploaded.size, 'path': dest_path}


@api_view(['POST'])
@parser_classes([MultiPartParser, FormParser])
@permission_classes([AllowAny])
def media_upload(request):
    error, info = _store_upload(request)
    if error is not None:
        return error
    return Response({'media_urls': [info['url']], 'url': info['url'], 'media_type': info['media_type'],
                     'size': info['size']}, status=status.HTTP_201_CREATED)


@api_view(['POST'])
@parser_classes([MultiPartParser, FormParser])
@permission_classes([IsAuthenticated])
def media_transcribe(request):
    """Upload an audio/video report and return its URL plus a Whisper transcript."""
    error, info = _store_upload(request)
    if error is not None:
        return error
    payload = {'media_urls': [info['url']], 'url': info['url'], 'media_type': info['media_type'],
               'size': info['size']}
    if info['media_type'] == 'image':
        return structured_error('Bad request', 'bad_request', details={'file': 'Send an audio or video file'},
                                status=status.HTTP_400_BAD_REQUEST)
    if info['size'] > 24 * 1024 * 1024:
        return Response({**payload, 'text': '', 'warning': 'Saved, but files over 24 MB cannot be transcribed'},
                        status=status.HTTP_201_CREATED)
    try:
        transcript = transcribe_audio(info['path'], language=request.data.get('language') or '')
    except AiUnavailable as exc:
        return Response({**payload, 'text': '', 'warning': str(exc)}, status=status.HTTP_201_CREATED)
    return Response({**payload, **transcript}, status=status.HTTP_201_CREATED)


@api_view(['POST'])
@permission_classes([IsAuthenticated])
def translate_story(request):
    """Translate headline/subhead/body into up to 5 languages (Groq, then VPS Ollama)."""
    ser = TranslateSerializer(data=request.data)
    if not ser.is_valid():
        return structured_error('Bad request', 'bad_request', details=ser.errors, status=status.HTTP_400_BAD_REQUEST)
    d = ser.validated_data
    story = None
    fields = {'title': d.get('title'), 'subhead': d.get('subhead'), 'body': d.get('body')}
    source = d.get('source_language') or 'en'
    if d.get('story_id'):
        story = Story.objects.filter(pk=d['story_id']).first()
        if story is None:
            raise NotFound('Story not found')
        if not can_manage_story(request.user, story):
            return structured_error('Forbidden', 'forbidden', details={'detail': 'Not your story'},
                                    status=status.HTTP_403_FORBIDDEN)
        if not any((v or '').strip() for v in fields.values()):
            fields = {'title': story.title, 'subhead': story.subhead, 'body': story.body}
            source = story.language or source
    try:
        translations = translate_story_fields(fields, source, d['target_languages'])
    except AiUnavailable as exc:
        return structured_error('AI unavailable', 'ai_unavailable', details={'detail': str(exc)},
                                status=status.HTTP_503_SERVICE_UNAVAILABLE)
    if story is not None and translations:
        story.translations = clean_translations({**(story.translations or {}), **translations})
        story.save(update_fields=['translations', 'updated_at'])
    return Response({
        'source_language': source,
        'translations': translations,
        'languages': {code: language_name(code) for code in translations},
        'story_id': story.id if story else None,
    })


@api_view(['POST'])
@permission_classes([IsAuthenticated])
def writing_assist_view(request):
    """Smart reporter helper: headline ideas, subhead, proofread, blog rewrite, tags, social post."""
    ser = AssistSerializer(data=request.data)
    if not ser.is_valid():
        return structured_error('Bad request', 'bad_request', details=ser.errors, status=status.HTTP_400_BAD_REQUEST)
    d = ser.validated_data
    try:
        out = writing_assist(d['action'], title=d.get('title') or '', body=d['body'], language=d['language'])
    except AiUnavailable as exc:
        return structured_error('AI unavailable', 'ai_unavailable', details={'detail': str(exc)},
                                status=status.HTTP_503_SERVICE_UNAVAILABLE)
    return Response({'action': d['action'], 'language': d['language'], **out})


@api_view(['GET', 'HEAD'])
@permission_classes([AllowAny])
def newsroom_languages(request):
    rtl = set(Story.RTL_LANGUAGES)
    return Response({
        'languages': [
            {'code': code, 'name': name, 'direction': 'rtl' if code in rtl else 'ltr'}
            for code, name in LANGUAGE_NAMES.items()
        ],
        'publish_targets': list(Story.PUBLISH_TARGETS),
        'formats': [{'value': v, 'label': l} for v, l in Story.FORMAT_CHOICES],
        'assist_actions': list(ASSIST_ACTIONS),
        'media': {k: {'extensions': list(v[0]), 'max_mb': v[1] // (1024 * 1024)} for k, v in MEDIA_RULES.items()},
    })


@api_view(['GET', 'POST'])
@permission_classes([IsAuthenticated])
def tasks_list_create(request):
    if request.method == 'GET':
        qs = ReleaseTask.objects.filter(user=request.user)
        return Response({'count': qs.count(), 'results': ReleaseTaskSerializer(qs, many=True).data})
    ser = ReleaseTaskSerializer(data=request.data)
    if not ser.is_valid():
        return structured_error('Bad request', 'bad_request', details=ser.errors, status=status.HTTP_400_BAD_REQUEST)
    task = ReleaseTask.objects.create(user=request.user, **ser.validated_data)
    return Response(ReleaseTaskSerializer(task).data, status=status.HTTP_201_CREATED)


@api_view(['PATCH', 'DELETE'])
@permission_classes([IsAuthenticated])
def task_detail(request, pk: int):
    try:
        task = ReleaseTask.objects.get(pk=pk, user=request.user)
    except ReleaseTask.DoesNotExist:
        raise NotFound('Task not found')
    if request.method == 'DELETE':
        task.delete()
        return Response(status=status.HTTP_204_NO_CONTENT)
    ser = ReleaseTaskSerializer(task, data=request.data, partial=True)
    if not ser.is_valid():
        return structured_error('Bad request', 'bad_request', details=ser.errors, status=status.HTTP_400_BAD_REQUEST)
    ser.save()
    return Response(ReleaseTaskSerializer(task).data)


@api_view(['POST'])
@permission_classes([AllowAny])
def auth_register(request):
    ser = AuthRegisterSerializer(data=request.data)
    if not ser.is_valid():
        return structured_error('Bad request', 'bad_request', details=ser.errors, status=status.HTTP_400_BAD_REQUEST)
    d = ser.validated_data
    if User.objects.filter(username=d['username']).exists():
        return structured_error('Bad request', 'bad_request', details={'username': ['Already exists']}, status=status.HTTP_400_BAD_REQUEST)
    if User.objects.filter(email=d['email']).exists():
        return structured_error('Bad request', 'bad_request', details={'email': ['Already exists']}, status=status.HTTP_400_BAD_REQUEST)
    user = User.objects.create_user(
        username=d['username'], email=d['email'], password=d['password'],
        first_name=d.get('first_name') or '', last_name=d.get('last_name') or '',
    )
    refresh = RefreshToken.for_user(user)
    return Response({
        'access': str(refresh.access_token),
        'refresh': str(refresh),
        'token': str(refresh.access_token),
        'user': UserSerializer(user).data,
    }, status=status.HTTP_201_CREATED)


@api_view(['POST'])
@permission_classes([AllowAny])
def auth_login(request):
    ser = AuthLoginSerializer(data=request.data)
    if not ser.is_valid():
        return structured_error('Bad request', 'bad_request', details=ser.errors, status=status.HTTP_400_BAD_REQUEST)
    d = ser.validated_data
    user = authenticate(username=d['username'], password=d['password'])
    if user is None and '@' in d['username']:
        match = User.objects.filter(email__iexact=d['username'].strip()).order_by('id').first()
        if match is not None:
            user = authenticate(username=match.get_username(), password=d['password'])
    if user is None:
        return structured_error('Unauthorized', 'unauthorized', details={'credentials': 'Invalid'}, status=status.HTTP_401_UNAUTHORIZED)
    refresh = RefreshToken.for_user(user)
    return Response({
        'access': str(refresh.access_token),
        'refresh': str(refresh),
        'token': str(refresh.access_token),
        'user': UserSerializer(user).data,
    })


@api_view(['POST'])
@permission_classes([IsAuthenticated])
def auth_logout(request):
    try:
        refresh_token = request.data.get('refresh')
        if refresh_token:
            token = RefreshToken(refresh_token)
            token.blacklist()
    except Exception:
        pass
    return Response({'message': 'Successfully logged out'})


@api_view(['GET', 'DELETE'])
@permission_classes([IsAuthenticated])
def users_me(request):
    if request.method == 'GET':
        return Response(UserSerializer(request.user).data)
    user = request.user
    ReleaseTask.objects.filter(user=user).delete()
    UserSettings.objects.filter(user=user).delete()
    Story.objects.filter(author=user).update(author=None)
    user.delete()
    return Response(status=status.HTTP_204_NO_CONTENT)


@api_view(['GET', 'PATCH'])
@permission_classes([IsAuthenticated])
def users_me_settings(request):
    profile, _ = UserSettings.objects.get_or_create(user=request.user)
    if request.method == 'GET':
        return Response(user_settings_payload(request.user, profile))
    body = request.data if isinstance(request.data, dict) else {}
    ser = UserSettingsPatchSerializer(data=body, partial=True)
    if not ser.is_valid():
        return structured_error('Bad request', 'bad_request', details=ser.errors, status=status.HTTP_400_BAD_REQUEST)
    stored = dict(profile.data) if isinstance(profile.data, dict) else {}
    stored.update(ser.validated_data)
    reserved = {'user_id', 'updated_at', 'created_at'}
    for key, value in body.items():
        if key in ser.fields or key in reserved:
            continue
        stored[key] = value
    profile.data = stored
    profile.save()
    return Response(user_settings_payload(request.user, profile))


@api_view(['GET', 'HEAD'])
@permission_classes([AllowAny])
def serve_newspaper_pdf(request):
    path = os.path.join(dj_settings.MEDIA_ROOT, 'newspaper.pdf')
    if not os.path.isfile(path):
        raise NotFound('PDF not found')
    return FileResponse(open(path, 'rb'), content_type='application/pdf', filename='newspaper.pdf')
