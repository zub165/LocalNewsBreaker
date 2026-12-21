"""BuildSmart Pro mobile hybrid sync endpoints."""
from django.db.models import Max
from django.utils import timezone
from rest_framework import status
from rest_framework.decorators import api_view, permission_classes
from rest_framework.permissions import AllowAny
from rest_framework.response import Response

from .copilot import build_plan, validate_copilot_params
from .errors import structured_error
from .estimator import build_mobile_estimate, get_estimate_presets, is_mobile_estimate_payload
from .models import BOQItem, Estimate, FloorPlan, Project
from .serializers import (
    BOQItemSerializer,
    EstimateSerializer,
    FloorPlanSerializer,
    FloorPlanSaveSerializer,
    MobileEstimateSerializer,
    ProjectPatchSerializer,
    ProjectSerializer,
)


def _touch_sync(project: Project) -> None:
    project.last_synced_at = timezone.now()
    project.save(update_fields=['last_synced_at', 'updated_at'])


def _project_payload(project: Project) -> dict:
    return {
        'api_version': 'v1',
        'kind': 'project_full',
        'project': ProjectSerializer(project).data,
        'boq_items': BOQItemSerializer(project.boq_items.all(), many=True).data,
        'estimates': EstimateSerializer(project.estimates.all(), many=True).data,
        'floor_plans': FloorPlanSerializer(project.floor_plans.all(), many=True).data,
        'floor_plan_rooms': project.floor_plan_rooms or {},
        'estimate_snapshot': project.estimate_snapshot or {},
        'todos': project.project_todos or [],
        'last_synced_at': project.last_synced_at.isoformat() if project.last_synced_at else None,
    }


@api_view(['GET', 'PUT', 'PATCH', 'DELETE'])
@permission_classes([AllowAny])
def project_sync(request, pk: int):
    try:
        project = Project.objects.get(pk=pk)
    except Project.DoesNotExist:
        return structured_error('Not found', 'not_found', status=status.HTTP_404_NOT_FOUND)

    if request.method == 'GET':
        return Response(_project_payload(project))

    if request.method == 'DELETE':
        project.delete()
        return Response(status=status.HTTP_204_NO_CONTENT)

    if request.method == 'PUT':
        body = request.data if isinstance(request.data, dict) else {}
        project_data = body.get('project', body)
        ser = ProjectSerializer(project, data=project_data, partial=True)
        if not ser.is_valid():
            return structured_error('Bad request', 'bad_request', details=ser.errors, status=status.HTTP_400_BAD_REQUEST)
        project = ser.save()
        for key in ('floor_plan_rooms', 'estimate_snapshot', 'project_todos'):
            if key in body:
                setattr(project, key, body[key])
        project.save()
        _touch_sync(project)
        return Response(_project_payload(project))

    # PATCH — partial section sync
    ser = ProjectPatchSerializer(data=request.data)
    if not ser.is_valid():
        return structured_error('Bad request', 'bad_request', details=ser.errors, status=status.HTTP_400_BAD_REQUEST)
    section = ser.validated_data['section']
    data = ser.validated_data['data']
    if section == 'project':
        ps = ProjectSerializer(project, data=data, partial=True)
        if not ps.is_valid():
            return structured_error('Bad request', 'bad_request', details=ps.errors, status=status.HTTP_400_BAD_REQUEST)
        ps.save()
    elif section == 'floor_plan':
        project.floor_plan_rooms = data
        project.save(update_fields=['floor_plan_rooms', 'updated_at'])
    elif section == 'estimate':
        project.estimate_snapshot = data
        project.save(update_fields=['estimate_snapshot', 'updated_at'])
    elif section == 'todos':
        if not isinstance(data, list):
            return structured_error('Bad request', 'bad_request', details={'data': 'must be a list'}, status=status.HTTP_400_BAD_REQUEST)
        project.project_todos = data
        project.save(update_fields=['project_todos', 'updated_at'])
    _touch_sync(project)
    return Response({'api_version': 'v1', 'section': section, 'updated': True, **_project_payload(project)})


@api_view(['GET', 'POST'])
@permission_classes([AllowAny])
def estimate_handler(request):
    if request.method == 'GET':
        region = request.query_params.get('region')
        return Response(get_estimate_presets(region))

    if is_mobile_estimate_payload(request.data):
        ser = MobileEstimateSerializer(data=request.data)
        if not ser.is_valid():
            return structured_error('Bad request', 'bad_request', details=ser.errors, status=status.HTTP_400_BAD_REQUEST)
        d = ser.validated_data
        result = build_mobile_estimate(
            region=d['region'],
            area_sqft=d['area_sqft'],
            quality=d.get('quality') or 'standard',
            floors=d.get('floors') or 1,
            bathrooms=d.get('bathrooms') or 2,
        )
        if 'error' in result:
            return Response(result, status=status.HTTP_400_BAD_REQUEST)
        return Response(result)

    from .serializers import EstimateSerializer as ES
    ser = ES(data=request.data)
    if not ser.is_valid():
        return structured_error('Bad request', 'bad_request', details=ser.errors, status=status.HTTP_400_BAD_REQUEST)
    estimate = ser.save()
    return Response(ES(estimate).data, status=status.HTTP_201_CREATED)


@api_view(['GET'])
@permission_classes([AllowAny])
def estimate_presets(request):
    region = request.query_params.get('region')
    return Response(get_estimate_presets(region))


@api_view(['GET', 'POST'])
@permission_classes([AllowAny])
def floor_plan_by_project(request, project_id: int):
    try:
        project = Project.objects.get(pk=project_id)
    except Project.DoesNotExist:
        return structured_error('Not found', 'not_found', status=status.HTTP_404_NOT_FOUND)

    if request.method == 'GET':
        fp = project.floor_plans.order_by('-created_at').first()
        return Response({
            'api_version': 'v1',
            'project_id': project_id,
            'floor_plan_rooms': project.floor_plan_rooms or {},
            'floor_plan': FloorPlanSerializer(fp).data if fp else None,
            'rooms_json': (fp.rooms_json if fp else []) or project.floor_plan_rooms or [],
        })

    ser = FloorPlanSaveSerializer(data=request.data)
    if not ser.is_valid():
        return structured_error('Bad request', 'bad_request', details=ser.errors, status=status.HTTP_400_BAD_REQUEST)
    d = ser.validated_data
    rooms = d['rooms_json']
    project.floor_plan_rooms = rooms if isinstance(rooms, dict) else {'rooms': rooms}
    project.save(update_fields=['floor_plan_rooms', 'updated_at'])
    fp = project.floor_plans.order_by('-created_at').first()
    if not fp:
        fp = FloorPlan(project=project, title=d.get('title') or f'Project {project_id} floor plan')
    fp.rooms_json = rooms
    if d.get('title'):
        fp.title = d['title']
    fp.save()
    _touch_sync(project)
    return Response({
        'api_version': 'v1',
        'project_id': project_id,
        'floor_plan': FloorPlanSerializer(fp).data,
        'floor_plan_rooms': project.floor_plan_rooms,
    }, status=status.HTTP_201_CREATED)


def _copilot_plan_from_body(data: dict):
    region = data.get('region')
    area = data.get('area') or data.get('area_sqft')
    baths = data.get('baths') or data.get('bathrooms')
    floors = data.get('floors')
    notes = (data.get('notes') or '').strip()
    params, err = validate_copilot_params(
        region,
        str(area) if area is not None else None,
        str(baths) if baths is not None else None,
        str(floors) if floors is not None else None,
    )
    if err:
        return None, err
    plan = build_plan(params)
    if notes:
        plan['notes'] = list(plan.get('notes', [])) + [f'User notes: {notes[:500]}']
    return {'api_version': 'v1', 'kind': 'copilot_plan', 'plan': plan}, None


@api_view(['POST'])
@permission_classes([AllowAny])
def copilot_plan_post(request):
    data = request.data if isinstance(request.data, dict) else {}
    body, err = _copilot_plan_from_body(data)
    if err:
        return Response(err, status=status.HTTP_400_BAD_REQUEST)
    return Response(body)


@api_view(['GET'])
@permission_classes([AllowAny])
def sync_status(request):
    agg = Project.objects.aggregate(last_sync=Max('last_synced_at'))
    last_sync = agg['last_sync']
    return Response({
        'api_version': 'v1',
        'server_time': timezone.now().isoformat(),
        'last_sync_time': last_sync.isoformat() if last_sync else None,
        'projects_count': Project.objects.count(),
        'pending_conflicts': 0,
    })
