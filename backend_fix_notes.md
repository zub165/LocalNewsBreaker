# Backend Fix Notes - Port 8001 (shared API)

Port **8001** is the **single** shared Django API (`citizen_news_backend`, often `citizen-news-api` in PM2). **Local News Breaker** and **BuildSmart Pro** both use the **same** base URL (`API_BASE_URL`); they differ by **feature paths** (news vs planner/copilot), not by assigning a different port per Flutter app.

## Quick Fix Commands

Run these on your VPS at `/home/newgen/citizen_news_backend`:

```bash
cd /home/newgen/citizen_news_backend
```

### 1. Create Model File (if missing)
```bash
cat > api/models.py << 'EOF'
from django.db import models

class Story(models.Model):
    CATEGORY_CHOICES = [
        ('world', 'World'),
        ('politics', 'Politics'),
        ('business', 'Business'),
        ('tech', 'Tech'),
        ('science', 'Science'),
        ('health', 'Health'),
        ('sports', 'Sports'),
        ('entertainment', 'Entertainment'),
        ('local', 'Local'),
    ]
    
    STATUS_CHOICES = [
        ('draft', 'Draft'),
        ('pending', 'Pending'),
        ('published', 'Published'),
        ('rejected', 'Rejected'),
    ]

    title = models.CharField(max_length=500)
    body = models.TextField()
    status = models.CharField(max_length=20, choices=STATUS_CHOICES, default='draft')
    category = models.CharField(max_length=20, choices=CATEGORY_CHOICES, default='world')
    truth_index = models.FloatField(null=True, blank=True)
    truth_rationale = models.TextField(blank=True, default='')
    media_urls = models.JSONField(default=list, blank=True)
    location = models.CharField(max_length=200, blank=True, default='')
    language = models.CharField(max_length=10, default='en')
    source = models.CharField(max_length=100, default='citizen_app')
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)
    published_at = models.DateTimeField(null=True, blank=True)

    class Meta:
        ordering = ['-created_at']

    def __str__(self):
        return self.title
EOF
```

### 2. Create Serializers
```bash
cat > api/serializers.py << 'EOF'
from rest_framework import serializers
from .models import Story

class StorySerializer(serializers.ModelSerializer):
    class Meta:
        model = Story
        fields = '__all__'

class StoryListSerializer(serializers.ModelSerializer):
    class Meta:
        model = Story
        fields = ['id', 'title', 'body', 'status', 'category', 'truth_index', 
                  'truth_rationale', 'media_urls', 'location', 'language', 
                  'source', 'created_at', 'updated_at', 'published_at']
EOF
```

### 3. Update Views
```bash
cat > api/views.py << 'EOF'
import json
from datetime import datetime
from django.http import JsonResponse
from django.views.decorators.csrf import csrf_exempt
from django.views.decorators.http import require_http_methods
from .models import Story
from .serializers import StorySerializer, StoryListSerializer

def health(request):
    return JsonResponse({"status": "ok", "timestamp": datetime.now().isoformat()})

def status(request):
    total = Story.objects.count()
    published = Story.objects.filter(status='published').count()
    pending = Story.objects.filter(status='pending').count()
    return JsonResponse({
        "status": "ok",
        "total_stories": total,
        "published": published,
        "pending": pending,
    })

@csrf_exempt
@require_http_methods(["POST"])
def submit_news(request):
    try:
        payload = json.loads(request.body.decode("utf-8"))
        story = Story.objects.create(
            title=payload.get('title', ''),
            body=payload.get('body', ''),
            category=payload.get('category', 'world'),
            status='pending',
            media_urls=payload.get('media_urls', []),
            location=payload.get('location', ''),
            language=payload.get('language', 'en'),
            source=payload.get('source', 'citizen_app'),
        )
        story.truth_index = 75.0
        story.truth_rationale = "Automated AI check pending review"
        story.save()
        return JsonResponse({
            "success": True,
            "message": "Story submitted successfully",
            "data": {"id": story.id, "truth_index": story.truth_index, "truth_rationale": story.truth_rationale}
        }, status=201)
    except Exception as e:
        return JsonResponse({"error": str(e)}, status=500)

@require_http_methods(["GET"])
def get_news(request):
    try:
        status_filter = request.GET.get('status', 'published')
        category_filter = request.GET.get('category')
        limit = int(request.GET.get('limit', 50))
        offset = int(request.GET.get('offset', 0))
        
        queryset = Story.objects.all()
        if status_filter: queryset = queryset.filter(status=status_filter)
        if category_filter: queryset = queryset.filter(category=category_filter)
        
        stories = queryset[offset:offset+limit]
        serializer = StoryListSerializer(stories, many=True)
        return JsonResponse({"stories": serializer.data, "total": queryset.count()}, safe=False)
    except Exception as e:
        return JsonResponse({"error": str(e)}, status=500)

@require_http_methods(["GET"])
def get_story(request, story_id):
    try:
        story = Story.objects.get(id=story_id)
        return JsonResponse(StorySerializer(story).data)
    except Story.DoesNotExist:
        return JsonResponse({"error": "Story not found"}, status=404)
    except Exception as e:
        return JsonResponse({"error": str(e)}, status=500)

@require_http_methods(["GET"])
def search_news(request):
    try:
        q = request.GET.get('q', '')
        queryset = Story.objects.filter(status='published')
        if q: queryset = queryset.filter(title__icontains=q) | queryset.filter(body__icontains=q)
        return JsonResponse(StoryListSerializer(queryset, many=True).data, safe=False)
    except Exception as e:
        return JsonResponse({"error": str(e)}, status=500)

@require_http_methods(["GET"])
def generate_pdf(request):
    return JsonResponse({"message": "PDF generation coming soon", "pdf_url": None})
EOF
```

### 4. Update URLs
```bash
cat > api/urls.py << 'EOF'
from django.urls import path
from . import views

urlpatterns = [
    path("health", views.health, name="health"),
    path("status", views.status, name="status"),
    path("submit", views.submit_news, name="submit_news"),
    path("news", views.get_news, name="get_news"),
    path("search", views.search_news, name="search_news"),
    path("generate-pdf", views.generate_pdf, name="generate_pdf"),
    path("stories/<int:story_id>", views.get_story, name="get_story"),
]
EOF
```

### 5. Run Migrations
```bash
python manage.py makemigrations api
python manage.py migrate
```

### 6. Start Server
```bash
python manage.py runserver 0.0.0.0:8001
```

---

## Test Endpoints

| Endpoint | Method | Test |
|----------|--------|------|
| `/api/health` | GET | `curl http://localhost:8001/api/health` |
| `/api/status` | GET | `curl http://localhost:8001/api/status` |
| `/api/news` | GET | `curl http://localhost:8001/api/news` |
| `/api/search?q=test` | GET | Search stories |
| `/api/submit` | POST | JSON body with title, body |

---

## Flutter Connection

The Flutter app is set to:
```
http://208.109.215.53:8001
```

Run Flutter:
```bash
flutter run -d "iPhone 17 Pro"
```