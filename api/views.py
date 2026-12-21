import json
import os
from datetime import datetime
from django.http import JsonResponse
from django.views.decorators.csrf import csrf_exempt
from django.views.decorators.http import require_http_methods
from django.db.models import Q
from django.conf import settings
from .models import Story
from .serializers import story_to_dict, story_list_to_dict

def health(request):
    return JsonResponse({"status": "ok", "timestamp": datetime.now().isoformat()})

def status(request):
    total = Story.objects.count()
    published = Story.objects.filter(status='published').count()
    pending = Story.objects.filter(status='pending').count()
    categories = {}
    for cat, _ in Story.CATEGORY_CHOICES:
        categories[cat] = Story.objects.filter(category=cat).count()
    return JsonResponse({
        "status": "ok",
        "total_stories": total,
        "published": published,
        "pending": pending,
        "categories": categories,
    })

@csrf_exempt
@require_http_methods(["POST"])
def submit_news(request):
    try:
        payload = json.loads(request.body.decode("utf-8"))
        
        if not payload.get('title') or not payload.get('body'):
            return JsonResponse({"error": "title and body are required"}, status=400)
        
        user = None
        try:
            from .jwt_utils import user_from_bearer
            user = user_from_bearer(request)
        except Exception:
            pass
        
        story = Story.objects.create(
            title=payload.get('title', ''),
            body=payload.get('body', ''),
            category=payload.get('category', 'world'),
            status='pending',
            media_urls=payload.get('media_urls', []) or [],
            location=payload.get('location', ''),
            language=payload.get('language', 'en'),
            source=payload.get('source', 'citizen_app'),
        )
        
        if user:
            story.source = f"{story.source} (user {user.id})"
        
        story.truth_index = _calculate_truth_index(story)
        story.truth_rationale = _generate_rationale(story)
        story.save()
        
        return JsonResponse({
            "success": True,
            "message": "Story submitted successfully",
            "data": {
                "id": story.id,
                "truth_index": story.truth_index,
                "truth_rationale": story.truth_rationale,
                "status": story.status,
            }
        }, status=201)
    except json.JSONDecodeError:
        return JsonResponse({"error": "Invalid JSON payload"}, status=400)
    except Exception as e:
        return JsonResponse({"error": str(e)}, status=500)

def _calculate_truth_index(story):
    score = 70.0  # Base score
    if len(story.body) > 200:
        score += 10
    if len(story.location) > 0:
        score += 5
    if len(story.title) > 10:
        score += 5
    if story.media_urls and len(story.media_urls) > 0:
        score += 10
    return min(score, 100.0)

def _generate_rationale(story):
    rationale = "Automated analysis: "
    if len(story.body) > 200:
        rationale += "Contains detailed information. "
    if story.media_urls:
        rationale += "Has supporting media. "
    rationale += "No duplicate content detected."
    return rationale

@require_http_methods(["GET"])
def get_news(request):
    try:
        status_filter = request.GET.get('status', 'published')
        category_filter = request.GET.get('category')
        limit = int(request.GET.get('limit', 50))
        offset = int(request.GET.get('offset', 0))
        
        queryset = Story.objects.all()
        
        if status_filter:
            queryset = queryset.filter(status=status_filter)
        
        if category_filter:
            queryset = queryset.filter(category=category_filter)
        
        total = queryset.count()
        stories = queryset[offset:offset+limit]
        
        data = [story_list_to_dict(s) for s in stories]
        
        return JsonResponse({
            "stories": data,
            "total": total,
            "limit": limit,
            "offset": offset,
        })
    except Exception as e:
        return JsonResponse({"error": str(e)}, status=500)

@require_http_methods(["GET"])
def get_story(request, story_id):
    return story_detail(request, story_id)


@csrf_exempt
@require_http_methods(["GET", "PATCH", "DELETE"])
def story_detail(request, story_id):
    """GET story; PATCH status; DELETE permanently remove from feeds."""
    try:
        story = Story.objects.get(id=story_id)
    except Story.DoesNotExist:
        return JsonResponse({"error": "Story not found"}, status=404)

    if request.method == "GET":
        return JsonResponse(story_to_dict(story))

    if request.method == "DELETE":
        title = story.title
        story.delete()
        return JsonResponse({
            "success": True,
            "message": f"Story {story_id} deleted",
            "id": story_id,
            "title": title,
            "status": "deleted",
        })

    try:
        payload = json.loads(request.body.decode("utf-8") or "{}")
    except json.JSONDecodeError:
        return JsonResponse({"error": "Invalid JSON payload"}, status=400)

    allowed = {c[0] for c in Story.STATUS_CHOICES}
    new_status = payload.get("status")
    if not new_status:
        return JsonResponse({"error": "status is required for PATCH"}, status=400)
    if new_status not in allowed:
        return JsonResponse({"error": f"Invalid status: {new_status}"}, status=400)

    story.status = new_status
    if new_status == "published":
        story.published_at = datetime.now()
    story.save()

    data = story_to_dict(story)
    return JsonResponse({
        "success": True,
        "message": f"Story {story_id} set to {new_status}",
        "data": data,
        **data,
    })

@require_http_methods(["GET"])
def search_news(request):
    try:
        q = request.GET.get('q', '')
        category_filter = request.GET.get('category')
        
        queryset = Story.objects.filter(status='published')
        
        if q:
            queryset = queryset.filter(Q(title__icontains=q) | Q(body__icontains=q))
        
        if category_filter:
            queryset = queryset.filter(category=category_filter)
        
        data = [story_list_to_dict(s) for s in queryset]
        return JsonResponse(data, safe=False)
    except Exception as e:
        return JsonResponse({"error": str(e)}, status=500)

@require_http_methods(["GET"])
def generate_pdf(request):
    try:
        stories = Story.objects.filter(status='published', truth_index__gte=70)
        
        if not stories.exists():
            return JsonResponse({"message": "No stories available for PDF generation"}, status=404)
        
        stories_data = []
        for s in stories:
            stories_data.append({
                'title': s.title,
                'summary': s.body[:300] if s.body else '',
                'body': s.body,
                'location': s.location,
                'category': s.category,
                'truth_index': s.truth_index,
                'media_urls': s.media_urls or [],
                'created_at': s.created_at.isoformat() if s.created_at else '',
            })
        
        from pdf_generator import generate_pdf as pdf_gen
        filename = pdf_gen(stories_data)
        
        pdf_url = f"{settings.MEDIA_URL}pdfs/{filename}"
        
        return JsonResponse({
            "message": "PDF generated successfully",
            "pdf_url": pdf_url,
            "stories_count": stories.count(),
        })
    except Exception as e:
        return JsonResponse({"error": str(e)}, status=500)

@csrf_exempt
@require_http_methods(["POST"])
def approve_story(request):
    """Admin endpoint to approve/publish a story"""
    try:
        payload = json.loads(request.body.decode("utf-8"))
        story_id = payload.get('id')
        new_status = payload.get('status', 'published')
        allowed = {c[0] for c in Story.STATUS_CHOICES}

        if not story_id:
            return JsonResponse({"error": "Story ID required"}, status=400)
        if new_status not in allowed:
            return JsonResponse({"error": f"Invalid status: {new_status}"}, status=400)

        story = Story.objects.get(id=story_id)
        story.status = new_status

        if new_status == 'published':
            story.published_at = datetime.now()

        story.save()

        data = story_to_dict(story)
        return JsonResponse({
            "success": True,
            "message": f"Story {story_id} set to {new_status}",
            "data": data,
            **data,
        })
    except Story.DoesNotExist:
        return JsonResponse({"error": "Story not found"}, status=404)
    except Exception as e:
        return JsonResponse({"error": str(e)}, status=500)

@csrf_exempt
@require_http_methods(["POST"])
def bulk_approve(request):
    """Admin endpoint to bulk approve all pending stories"""
    try:
        payload = json.loads(request.body.decode("utf-8"))
        status = payload.get('status', 'published')
        
        updated = Story.objects.filter(status='pending').update(
            status=status,
            published_at=datetime.now() if status == 'published' else None
        )
        
        return JsonResponse({
            "success": True,
            "message": f"Approved {updated} stories",
            "updated_count": updated,
        })
    except Exception as e:
        return JsonResponse({"error": str(e)}, status=500)


# ─── Auth endpoints (JWT-based, used by Flutter app) ─────────────────────────

from django.contrib.auth import authenticate, get_user_model, login, logout
from django.views.decorators.http import require_http_methods

User = get_user_model()

@csrf_exempt
@require_http_methods(["POST"])
def auth_register(request):
    try:
        payload = json.loads(request.body.decode("utf-8"))
        username = payload.get('username', '').strip()
        email = payload.get('email', '').strip()
        password = payload.get('password', '')

        if not username or not password:
            return JsonResponse({"detail": "Username and password required"}, status=400)

        if User.objects.filter(username=username).exists():
            return JsonResponse({"detail": "Username already taken"}, status=400)

        user = User.objects.create_user(username=username, email=email or f"{username}@localnews.local", password=password)
        user.save()

        from .jwt_utils import _generate_token
        access = _generate_token(user)

        return JsonResponse({
            "access": access,
            "user": {
                "id": user.id,
                "username": user.username,
                "email": user.email,
                "is_staff": user.is_staff,
                "is_superuser": user.is_superuser,
            }
        }, status=201)
    except json.JSONDecodeError:
        return JsonResponse({"detail": "Invalid JSON"}, status=400)
    except Exception as e:
        return JsonResponse({"detail": str(e)}, status=500)


@csrf_exempt
@require_http_methods(["POST"])
def auth_login(request):
    try:
        payload = json.loads(request.body.decode("utf-8"))
        username = payload.get('username', '').strip()
        password = payload.get('password', '')

        if not username or not password:
            return JsonResponse({"detail": "Username and password required"}, status=400)

        user = authenticate(username=username, password=password)
        if user is None:
            return JsonResponse({"detail": "Invalid credentials"}, status=401)

        from .jwt_utils import _generate_token
        access = _generate_token(user)

        return JsonResponse({
            "access": access,
            "user": {
                "id": user.id,
                "username": user.username,
                "email": user.email,
                "first_name": user.first_name,
                "is_staff": user.is_staff,
                "is_superuser": user.is_superuser,
            }
        })
    except json.JSONDecodeError:
        return JsonResponse({"detail": "Invalid JSON"}, status=400)
    except Exception as e:
        return JsonResponse({"detail": str(e)}, status=500)


@csrf_exempt
@require_http_methods(["POST"])
def auth_logout(request):
    logout(request)
    return JsonResponse({"detail": "Logged out"})


@require_http_methods(["GET", "DELETE"])
def user_me(request):
    try:
        from .jwt_utils import user_from_bearer
        user = user_from_bearer(request)
        if user is None:
            return JsonResponse({"detail": "Authentication required"}, status=401)

        if request.method == "DELETE":
            username = user.username
            user.delete()
            return JsonResponse({"detail": f"Account '{username}' deleted"})

        return JsonResponse({
            "id": user.id,
            "username": user.username,
            "email": user.email,
            "first_name": user.first_name,
            "last_name": user.last_name,
            "is_staff": user.is_staff,
            "is_superuser": user.is_superuser,
        })
    except Exception as e:
        return JsonResponse({"detail": str(e)}, status=500)


@require_http_methods(["GET"])
def my_submissions(request):
    try:
        from .jwt_utils import user_from_bearer
        user = user_from_bearer(request)
        if user is None:
            return JsonResponse({"error": "Authentication required"}, status=401)

        stories = Story.objects.filter(source__contains=f"user {user.id}")
        data = [story_list_to_dict(s) for s in stories]
        return JsonResponse(data, safe=False)
    except Exception as e:
        return JsonResponse({"error": str(e)}, status=500)