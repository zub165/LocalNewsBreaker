import json

from django.http import JsonResponse
from django.views.decorators.csrf import csrf_exempt
from django.views.decorators.http import require_http_methods

from .jwt_utils import user_from_bearer
from .models import UserSettings

DEFAULT_SETTINGS = {
    'dark_mode': False,
    'notifications_enabled': True,
    'default_category': 'local',
    'language': 'en',
}


def _serialize(settings_obj):
    return {
        'dark_mode': settings_obj.dark_mode,
        'notifications_enabled': settings_obj.notifications_enabled,
        'default_category': settings_obj.default_category,
        'language': settings_obj.language,
        'updated_at': settings_obj.updated_at.isoformat(),
    }


def _require_user(request):
    user = user_from_bearer(request)
    if user is not None:
        return user
    if hasattr(request, 'user') and request.user.is_authenticated:
        return request.user
    return None


@csrf_exempt
@require_http_methods(['GET', 'PATCH'])
def user_settings(request):
    """
    GET/PATCH /api/v1/users/me/settings/
    Requires Authorization: Bearer <JWT>
    """
    user = _require_user(request)
    if user is None:
        return JsonResponse({'detail': 'Authentication credentials were not provided.'}, status=401)

    settings_obj, _ = UserSettings.objects.get_or_create(user=user, defaults=DEFAULT_SETTINGS)

    if request.method == 'GET':
        return JsonResponse(_serialize(settings_obj))

    try:
        payload = json.loads(request.body.decode('utf-8') or '{}')
    except json.JSONDecodeError:
        return JsonResponse({'detail': 'Invalid JSON'}, status=400)

    if 'dark_mode' in payload:
        settings_obj.dark_mode = bool(payload['dark_mode'])
    if 'notifications_enabled' in payload:
        settings_obj.notifications_enabled = bool(payload['notifications_enabled'])
    if 'default_category' in payload:
        cat = str(payload['default_category']).lower()
        if cat in dict(UserSettings.CATEGORY_CHOICES):
            settings_obj.default_category = cat
    if 'language' in payload:
        lang = str(payload['language']).lower()[:10]
        if lang in dict(UserSettings.LANGUAGE_CHOICES):
            settings_obj.language = lang

    settings_obj.save()
    return JsonResponse(_serialize(settings_obj))
