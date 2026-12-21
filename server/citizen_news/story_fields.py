"""Shared story serializer helpers."""
from __future__ import annotations

SUMMARY_MAX = 240


def story_summary(obj) -> str:
    if obj.summary and obj.summary.strip():
        return obj.summary.strip()
    body = ' '.join((obj.body or '').split())
    if len(body) > SUMMARY_MAX:
        return f'{body[:SUMMARY_MAX - 3].rstrip()}...'
    return body or (obj.title or '')[:SUMMARY_MAX]


def normalize_truth_index(value) -> float | None:
    if value is None:
        return None
    try:
        score = float(value)
    except (TypeError, ValueError):
        return None
    if score > 1.0:
        score = score / 100.0
    return round(max(0.0, min(1.0, score)), 3)


EDITOR_GROUPS = ('editor', 'admin')


def user_role(user) -> str:
    if not user or not getattr(user, 'is_authenticated', False):
        return 'guest'
    if user.is_superuser:
        return 'admin'
    if user.is_staff or user.groups.filter(name__in=EDITOR_GROUPS).exists():
        return 'editor'
    return 'reporter'


def is_editor(user) -> bool:
    return user_role(user) in ('editor', 'admin')


def can_manage_story(user, story) -> bool:
    """Editors manage every story; reporters only their own unpublished ones."""
    if is_editor(user):
        return True
    return bool(
        user and getattr(user, 'is_authenticated', False)
        and story.author_id == user.id
        and story.status != 'published'
    )


def clean_language(code) -> str:
    code = (str(code or 'en').strip().lower().replace('_', '-'))[:32]
    return code or 'en'


def clean_targets(values) -> list:
    from .models import Story
    if isinstance(values, str):
        values = [v.strip() for v in values.split(',')]
    out = []
    for v in values or []:
        v = str(v).strip().lower()
        if v in Story.PUBLISH_TARGETS and v not in out:
            out.append(v)
    return out or ['online']


def clean_tags(values) -> list:
    if isinstance(values, str):
        values = values.split(',')
    out = []
    for v in values or []:
        tag = str(v).strip().lstrip('#')[:40]
        if tag and tag.lower() not in [t.lower() for t in out]:
            out.append(tag)
    return out[:12]


def clean_translations(value) -> dict:
    if not isinstance(value, dict):
        return {}
    out = {}
    for lang, fields in list(value.items())[:12]:
        if not isinstance(fields, dict):
            continue
        entry = {
            k: str(fields.get(k) or '')[:limit]
            for k, limit in (('title', 500), ('subhead', 300), ('body', 20000), ('summary', 1000))
            if str(fields.get(k) or '').strip()
        }
        if entry:
            out[clean_language(lang)] = entry
    return out
