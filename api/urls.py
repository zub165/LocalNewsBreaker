from django.urls import path
from . import views
from . import settings_views

urlpatterns = [
    path("health", views.health, name="health"),
    path("status", views.status, name="status"),
    path("submit", views.submit_news, name="submit_news"),
    path("news", views.get_news, name="get_news"),
    path("search", views.search_news, name="search_news"),
    path("generate-pdf", views.generate_pdf, name="generate_pdf"),
    path("stories/<int:story_id>", views.story_detail, name="story_detail"),
    path("approve", views.approve_story, name="approve_story"),
    path("bulk-approve", views.bulk_approve, name="bulk_approve"),
    # Auth endpoints
    path("auth/register/", views.auth_register, name="auth_register"),
    path("auth/login/", views.auth_login, name="auth_login"),
    path("auth/logout/", views.auth_logout, name="auth_logout"),
    path("users/me/", views.user_me, name="user_me"),
    path("news/my/", views.my_submissions, name="my_submissions"),
    # v1 — mirror combined-api on GoDaddy :8004
    path("v1/health/", views.health, name="v1_health"),
    path("v1/submit/", views.submit_news, name="v1_submit"),
    path("v1/news/", views.get_news, name="v1_get_news"),
    path("v1/search/", views.search_news, name="v1_search"),
    path("v1/generate-pdf/", views.generate_pdf, name="v1_generate_pdf"),
    path("v1/stories/<int:story_id>/", views.story_detail, name="v1_story_detail"),
    path("v1/approve/", views.approve_story, name="v1_approve"),
    path("v1/auth/register/", views.auth_register, name="v1_auth_register"),
    path("v1/auth/login/", views.auth_login, name="v1_auth_login"),
    path("v1/auth/logout/", views.auth_logout, name="v1_auth_logout"),
    path("v1/users/me/", views.user_me, name="v1_user_me"),
    path("v1/users/me/settings/", settings_views.user_settings, name="v1_user_settings"),
    path("v1/news/my/", views.my_submissions, name="v1_my_submissions"),
]
