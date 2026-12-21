"""RSS ingest + Settings news-sources API."""
from rest_framework import status
from rest_framework.decorators import api_view, permission_classes
from rest_framework.permissions import AllowAny
from rest_framework.response import Response

from .errors import structured_error
from .models import NewsSource
from .rss_service import ingest_feeds, seed_default_news_sources
from .serializers import NewsSourceSerializer, RssIngestSerializer


@api_view(['GET'])
@permission_classes([AllowAny])
def list_news_sources(request):
    qs = NewsSource.objects.all()
    enabled = request.query_params.get('enabled')
    if enabled in ('1', 'true', 'yes'):
        qs = qs.filter(enabled=True)
    elif enabled in ('0', 'false', 'no'):
        qs = qs.filter(enabled=False)
    return Response({
        'api_version': 'v1',
        'kind': 'news_sources',
        'count': qs.count(),
        'results': NewsSourceSerializer(qs, many=True).data,
    })


@api_view(['GET'])
@permission_classes([AllowAny])
def news_source_detail(request, slug: str):
    try:
        source = NewsSource.objects.get(slug=slug)
    except NewsSource.DoesNotExist:
        return structured_error('Not found', 'not_found', status=status.HTTP_404_NOT_FOUND)
    return Response(NewsSourceSerializer(source).data)


@api_view(['POST'])
@permission_classes([AllowAny])
def rss_ingest(request):
    ser = RssIngestSerializer(data=request.data)
    if not ser.is_valid():
        return structured_error('Bad request', 'bad_request', details=ser.errors, status=status.HTTP_400_BAD_REQUEST)
    d = ser.validated_data
    if d.get('seed_defaults'):
        seed_default_news_sources()
    if not d.get('slug') and not d.get('all'):
        if d.get('seed_defaults'):
            qs = NewsSource.objects.all()
            return Response({
                'api_version': 'v1', 'kind': 'rss_seed', 'seeded': True,
                'count': qs.count(),
                'results': NewsSourceSerializer(qs, many=True).data,
            })
        return structured_error('Bad request', 'bad_request', details={'message': 'Provide slug or all=true'}, status=status.HTTP_400_BAD_REQUEST)
    result = ingest_feeds(
        slug=d.get('slug'),
        all_enabled=d.get('all', False),
        limit_per_feed=d.get('limit_per_feed', 20),
    )
    if result.get('code') == 'bad_request':
        return structured_error('Bad request', 'bad_request', details={'message': result['error']}, status=status.HTTP_400_BAD_REQUEST)
    if result.get('code') == 'not_found':
        return structured_error('Not found', 'not_found', details={'message': result['error']}, status=status.HTTP_404_NOT_FOUND)
    return Response(result)


@api_view(['POST'])
@permission_classes([AllowAny])
def news_sources_seed(request):
    created = seed_default_news_sources()
    qs = NewsSource.objects.all()
    return Response({
        'api_version': 'v1',
        'seeded': True,
        'created': created,
        'count': qs.count(),
        'results': NewsSourceSerializer(qs, many=True).data,
    })
