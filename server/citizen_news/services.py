from __future__ import annotations
from typing import TYPE_CHECKING

from django.conf import settings

from .ai_module import analyze_story_content, _fallback_summary

if TYPE_CHECKING:
    from .models import Story


def compute_truth_placeholder(body: str, media_urls: list) -> tuple[float, str]:
    """Legacy heuristic — kept for tests and offline fallback."""
    n = len(body.strip())
    base = 0.35
    length_boost = min(0.45, n / 4000 * 0.45)
    media_boost = 0.15 if media_urls else 0.0
    caps_penalty = 0.05 if body.isupper() and n > 80 else 0.0
    score = max(0.0, min(1.0, base + length_boost + media_boost - caps_penalty))
    rationale = f'Length factor: {n} chars; media links: {len(media_urls)}; heuristic only (not fact-checking).'
    return round(score, 3), rationale


def apply_truth_to_story(story: 'Story', *, use_ai: bool | None = None) -> None:
    if use_ai is None:
        source = (story.source or '').strip().lower()
        use_ai = not source.startswith('rss:')
    if use_ai and getattr(settings, 'TRUTH_AI_ENABLED', True):
        score, rationale, summary, model_version = analyze_story_content(
            story.title,
            story.body,
            category=story.category,
            location=story.location or '',
            media_urls=story.media_urls or [],
        )
    else:
        score, rationale = compute_truth_placeholder(story.body, story.media_urls or [])
        summary = _fallback_summary(story.title, story.body)
        model_version = 'heuristic_v1'
    story.truth_index = score
    story.truth_rationale = rationale
    story.summary = summary or _fallback_summary(story.title, story.body)
    story.model_version = model_version


def should_auto_publish_local_citizen(story: 'Story') -> bool:
    if not getattr(settings, 'AUTO_PUBLISH_LOCAL_CITIZEN', True):
        return False
    if story.category != 'local':
        return False
    source = (story.source or '').strip().lower()
    return source in ('', 'citizen_app', 'citizen', 'mobile')
