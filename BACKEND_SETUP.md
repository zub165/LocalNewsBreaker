# Backend Category Support Setup

## Step 1: Create/update files

### api/models.py
```python
# Already created with Story model including category field
```

### api/serializers.py  
```python
# Already created with StorySerializer and StoryListSerializer
```

### api/views.py
```python
# Already created with category filtering support
```

### api/urls.py
```python
# Already created with all endpoints
```

---

## Step 2: Run on your VPS

```bash
cd /home/newgen/citizen_news_backend

# Make migrations
python manage.py makemigrations api

# Migrate
python manage.py migrate

# Create superuser (optional)
python manage.py createsuperuser

# Run server
python manage.py runserver 0.0.0.0:8001
```

---

## Step 3: Test API

```bash
# Health check
curl http://localhost:8001/api/health

# Status with categories
curl http://localhost:8001/api/status

# Get news (published)
curl http://localhost:8001/api/news

# Get news by category
curl http://localhost:8001/api/news?category=world

# Submit story
curl -X POST http://localhost:8001/api/submit \
  -H "Content-Type: application/json" \
  -d '{"title":"Test Story","body":"This is a test story","category":"world","location":"New York"}'
```

---

## Categories Available
- world
- politics  
- business
- tech
- science
- health
- sports
- entertainment
- local