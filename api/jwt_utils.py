"""Resolve Django user from Authorization: Bearer JWT (SimpleJWT-compatible payload)."""
from django.conf import settings
from django.contrib.auth import get_user_model

try:
    import jwt
except ImportError:  # pragma: no cover
    jwt = None


def _generate_token(user):
    """Generate a JWT access token for a user."""
    import time
    payload = {
        'user_id': user.pk,
        'sub': str(user.pk),
        'username': user.username,
        'iat': int(time.time()),
        'exp': int(time.time()) + 86400 * 7,  # 7 days
    }
    if jwt is not None:
        return jwt.encode(payload, settings.SECRET_KEY, algorithm='HS256')
    # Fallback for when PyJWT is not installed
    import base64, json as _json
    header = base64.urlsafe_b64encode(_json.dumps({'typ': 'JWT', 'alg': 'HS256'}).encode()).rstrip(b'=').decode()
    body = base64.urlsafe_b64encode(_json.dumps(payload).encode()).rstrip(b'=').decode()
    return f'{header}.{body}.unsigned'


def user_from_bearer(request):
    auth = request.META.get('HTTP_AUTHORIZATION', '')
    if not auth.startswith('Bearer '):
        return None
    if jwt is None:
        return None
    token = auth[7:].strip()
    if not token:
        return None
    try:
        payload = jwt.decode(token, settings.SECRET_KEY, algorithms=['HS256'])
    except Exception:
        return None
    user_id = payload.get('user_id') or payload.get('sub')
    if user_id is None:
        return None
    User = get_user_model()
    return User.objects.filter(pk=user_id).first()
