from rest_framework.views import exception_handler
from rest_framework.response import Response
import logging

logger = logging.getLogger(__name__)

def api_exception_handler(exc, context):
    response = exception_handler(exc, context)
    if response is None:
        logger.exception('Unhandled API exception: %s', exc, exc_info=exc)
        return Response({'error': 'Internal server error', 'code': 'server_error', 'details': {}}, status=500)
    status_code = response.status_code
    data = response.data
    if isinstance(data, dict) and 'error' in data and 'code' in data:
        return response
    if status_code == 429:
        return Response({'error': 'Too many requests', 'code': 'throttled', 'details': data if isinstance(data, dict) else {}}, status=429)
    if isinstance(data, dict) and 'detail' in data and len(data) == 1:
        code = 'error'
        if status_code == 404: code = 'not_found'
        elif status_code == 401: code = 'unauthorized'
        elif status_code == 403: code = 'forbidden'
        elif status_code == 400: code = 'bad_request'
        return Response({'error': str(data['detail']), 'code': code, 'details': {}}, status=status_code)
    if isinstance(data, dict):
        err = 'Bad request' if status_code == 400 else 'Request error'
        code = 'validation_error' if status_code == 400 else 'error'
        return Response({'error': err, 'code': code, 'details': data}, status=status_code)
    return Response({'error': 'Request error', 'code': 'error', 'details': {'raw': data}}, status=status_code)
