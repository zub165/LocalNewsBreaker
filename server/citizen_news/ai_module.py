"""Truth Index + summary via Ollama (Llama) or OpenAI, with heuristic fallback."""
from __future__ import annotations

import json
import logging
import re
import urllib.error
import urllib.request
from typing import Any

from django.conf import settings

logger = logging.getLogger(__name__)

_TRUTH_PROMPT = """You are a news credibility analyst. Score the following citizen news submission.

Title: {title}
Category: {category}
Location: {location}
Body:
{body}

Respond with JSON only:
{{
  "truth_index": <float 0.0-1.0, how credible/plausible the story appears>,
  "rationale": "<one or two sentences explaining the score>",
  "summary": "<1-2 sentence neutral summary for a news feed, max 240 chars>"
}}

Score higher for specific facts, named places, balanced tone, and corroboratable claims.
Score lower for sensationalism, missing details, conspiracy tone, or unverifiable claims.
Do not fact-check external URLs; judge plausibility and reporting quality only."""


def _clip_score(value: Any) -> float:
    try:
        score = float(value)
    except (TypeError, ValueError):
        return 0.35
    return round(max(0.0, min(1.0, score)), 3)


def _extract_json(text: str) -> dict | None:
    text = (text or '').strip()
    if not text:
        return None
    try:
        return json.loads(text)
    except json.JSONDecodeError:
        pass
    match = re.search(r'\{[\s\S]*\}', text)
    if not match:
        return None
    try:
        return json.loads(match.group(0))
    except json.JSONDecodeError:
        return None


def _heuristic(title: str, body: str, media_urls: list) -> tuple[float, str, str]:
    n = len(body.strip())
    base = 0.35
    length_boost = min(0.45, n / 4000 * 0.45)
    media_boost = 0.15 if media_urls else 0.0
    caps_penalty = 0.05 if body.isupper() and n > 80 else 0.0
    score = max(0.0, min(1.0, base + length_boost + media_boost - caps_penalty))
    summary = _fallback_summary(title, body)
    rationale = f'Length factor: {n} chars; media links: {len(media_urls)}; heuristic fallback.'
    return round(score, 3), rationale, summary


def _fallback_summary(title: str, body: str) -> str:
    text = ' '.join((body or '').split())
    if len(text) > 240:
        return f'{text[:237].rstrip()}...'
    return text or title[:240]


def _ollama_analyze(title: str, body: str, *, category: str, location: str) -> dict | None:
    base = getattr(settings, 'OLLAMA_BASE_URL', 'http://127.0.0.1:11434').rstrip('/')
    model = getattr(settings, 'OLLAMA_MODEL', 'docsoncalls-assistant:latest')
    prompt = _TRUTH_PROMPT.format(
        title=title[:500],
        category=category or 'local',
        location=location or 'unknown',
        body=body[:6000],
    )
    payload = json.dumps({
        'model': model,
        'messages': [{'role': 'user', 'content': prompt}],
        'stream': False,
        'format': 'json',
    }).encode()
    req = urllib.request.Request(
        f'{base}/api/chat',
        data=payload,
        headers={'Content-Type': 'application/json'},
        method='POST',
    )
    try:
        with urllib.request.urlopen(req, timeout=getattr(settings, 'TRUTH_AI_TIMEOUT', 45)) as resp:
            data = json.loads(resp.read().decode())
    except (urllib.error.URLError, TimeoutError, json.JSONDecodeError) as exc:
        logger.warning('Ollama truth analyze failed: %s', exc)
        return None
    content = (data.get('message') or {}).get('content') or ''
    parsed = _extract_json(content)
    if not parsed:
        logger.warning('Ollama returned non-JSON content')
        return None
    return parsed


def _openai_analyze(title: str, body: str, *, category: str, location: str) -> dict | None:
    api_key = getattr(settings, 'OPENAI_API_KEY', '') or ''
    if not api_key.strip():
        return None
    try:
        from openai import OpenAI
    except ImportError:
        return None
    model = getattr(settings, 'OPENAI_MODEL', 'gpt-4')
    client = OpenAI(api_key=api_key)
    prompt = _TRUTH_PROMPT.format(
        title=title[:500],
        category=category or 'local',
        location=location or 'unknown',
        body=body[:6000],
    )
    try:
        resp = client.chat.completions.create(
            model=model,
            messages=[{'role': 'user', 'content': prompt}],
            response_format={'type': 'json_object'},
            temperature=0.2,
            timeout=getattr(settings, 'TRUTH_AI_TIMEOUT', 45),
        )
        content = resp.choices[0].message.content or ''
        return _extract_json(content)
    except Exception as exc:
        logger.warning('OpenAI truth analyze failed: %s', exc)
        return None


def analyze_story_content(
    title: str,
    body: str,
    *,
    category: str = 'local',
    location: str = '',
    media_urls: list | None = None,
) -> tuple[float, str, str, str]:
    """Return truth_index, rationale, summary, model_version."""
    media_urls = media_urls or []
    if not getattr(settings, 'TRUTH_AI_ENABLED', True):
        score, rationale, summary = _heuristic(title, body, media_urls)
        return score, rationale, summary, 'heuristic_v1'

    parsed = None
    provider = getattr(settings, 'TRUTH_AI_PROVIDER', 'ollama').lower()
    if provider == 'openai':
        parsed = _openai_analyze(title, body, category=category, location=location)
        model_version = f'openai:{getattr(settings, "OPENAI_MODEL", "gpt-4")}'
    else:
        parsed = _ollama_analyze(title, body, category=category, location=location)
        model_version = f'ollama:{getattr(settings, "OLLAMA_MODEL", "docsoncalls-assistant:latest")}'

    if not parsed and provider != 'openai':
        parsed = _openai_analyze(title, body, category=category, location=location)
        if parsed:
            model_version = f'openai:{getattr(settings, "OPENAI_MODEL", "gpt-4")}'

    if parsed:
        score = _clip_score(parsed.get('truth_index'))
        rationale = str(parsed.get('rationale') or '').strip()[:2000]
        summary = str(parsed.get('summary') or '').strip()[:1000]
        if not summary:
            summary = _fallback_summary(title, body)
        if not rationale:
            rationale = 'AI credibility assessment.'
        return score, rationale, summary, model_version

    score, rationale, summary = _heuristic(title, body, media_urls)
    return score, rationale, summary, 'heuristic_v1'


# ── Multilingual newsroom: translation + writing assistant ─────────────

LANGUAGE_NAMES = {
    'en': 'English', 'ur': 'Urdu', 'ar': 'Arabic', 'hi': 'Hindi', 'bn': 'Bengali',
    'pa': 'Punjabi', 'fa': 'Persian', 'ps': 'Pashto', 'sd': 'Sindhi', 'es': 'Spanish',
    'fr': 'French', 'de': 'German', 'it': 'Italian', 'pt': 'Portuguese', 'ru': 'Russian',
    'zh': 'Chinese (Simplified)', 'ja': 'Japanese', 'ko': 'Korean', 'tr': 'Turkish',
    'id': 'Indonesian', 'ms': 'Malay', 'sw': 'Swahili', 'ta': 'Tamil', 'te': 'Telugu',
    'gu': 'Gujarati', 'mr': 'Marathi', 'he': 'Hebrew', 'nl': 'Dutch', 'pl': 'Polish',
    'uk': 'Ukrainian', 'vi': 'Vietnamese', 'th': 'Thai', 'fil': 'Filipino',
}

ASSIST_ACTIONS = ('headline', 'summary', 'proofread', 'blog', 'tags', 'social', 'expand')


class AiUnavailable(Exception):
    pass


def language_name(code: str) -> str:
    code = (code or 'en').split('-')[0].lower()
    return LANGUAGE_NAMES.get(code, code)


def _post_json(url: str, body: dict, *, headers: dict | None = None, timeout: int = 120) -> dict:
    req = urllib.request.Request(
        url,
        data=json.dumps(body).encode(),
        headers={'Content-Type': 'application/json', 'User-Agent': 'LocalNewsBreaker/1.0', **(headers or {})},
        method='POST',
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.loads(resp.read().decode())


def _groq_chat(prompt: str, json_mode: bool) -> str | None:
    api_key = (getattr(settings, 'GROQ_API_KEY', '') or '').strip()
    if not api_key:
        return None
    body = {
        'model': getattr(settings, 'NEWSROOM_GROQ_MODEL', '') or 'openai/gpt-oss-120b',
        'messages': [{'role': 'user', 'content': prompt}],
        'temperature': 0.3,
        'max_tokens': 4096,
    }
    if json_mode:
        body['response_format'] = {'type': 'json_object'}
    data = _post_json('https://api.groq.com/openai/v1/chat/completions', body,
                      headers={'Authorization': f'Bearer {api_key}'}, timeout=60)
    return ((data.get('choices') or [{}])[0].get('message') or {}).get('content')


def _ollama_chat(prompt: str, json_mode: bool) -> str | None:
    base = getattr(settings, 'OLLAMA_BASE_URL', 'http://127.0.0.1:11434').rstrip('/')
    body = {
        'model': getattr(settings, 'NEWSROOM_OLLAMA_MODEL', '') or 'qwen2.5:3b',
        'messages': [{'role': 'user', 'content': prompt}],
        'stream': False,
        'options': {'temperature': 0.3},
    }
    if json_mode:
        body['format'] = 'json'
    data = _post_json(f'{base}/api/chat', body, timeout=getattr(settings, 'NEWSROOM_AI_TIMEOUT', 180))
    return (data.get('message') or {}).get('content')


_PROVIDERS = {'groq': _groq_chat, 'ollama': _ollama_chat}


def newsroom_chat(prompt: str, *, json_mode: bool = False) -> str:
    """Single-turn chat: Groq (better Urdu/Arabic) then VPS Ollama. Raises AiUnavailable."""
    order = getattr(settings, 'NEWSROOM_LLM_ORDER', '') or 'groq,ollama'
    for name in [p.strip() for p in order.split(',') if p.strip() in _PROVIDERS]:
        try:
            content = (_PROVIDERS[name](prompt, json_mode) or '').strip()
        except (urllib.error.URLError, TimeoutError, json.JSONDecodeError, OSError, KeyError, IndexError) as exc:
            logger.warning('Newsroom AI provider %s failed: %s', name, exc)
            continue
        if content:
            return content
    raise AiUnavailable('AI server is busy or offline — try again in a minute.')


def _strip_wrapping(text: str) -> str:
    text = (text or '').strip()
    if len(text) >= 2 and text[0] == text[-1] and text[0] in '"\'“”«»':
        text = text[1:-1].strip()
    return text


def translate_text(text: str, source: str, target: str) -> str:
    text = (text or '').strip()
    if not text:
        return ''
    digits = ' Use Urdu digits ۰-۹ only if the source already uses them.' if target == 'ur' else ''
    prompt = (
        f'Translate the news text below from {language_name(source)} to {language_name(target)}. '
        'Keep names, numbers, dates and quotes accurate. Keep paragraph breaks. '
        'Use a neutral journalistic tone. Return only the translation with no notes or quotation marks.'
        f'{digits}\n\n{text}'
    )
    return _strip_wrapping(newsroom_chat(prompt))


def translate_story_fields(fields: dict, source: str, targets: list[str]) -> dict:
    """Return {lang: {title, subhead, body}} for every target language."""
    present = {k: (fields.get(k) or '').strip() for k in ('title', 'subhead', 'body')}
    present = {k: v for k, v in present.items() if v}
    out = {}
    for target in targets:
        if target == source or not present:
            continue
        prompt = (
            f'You are a newsroom translator. Translate every value of this JSON news story from '
            f'{language_name(source)} to {language_name(target)}. "title" is the headline, "subhead" the deck, '
            '"body" the article. Keep names, numbers, dates and quotes accurate, keep paragraph breaks, use a '
            'neutral journalistic tone and natural native wording. Respond with JSON only, same keys, plain text '
            f'values, no markdown.\n\n{json.dumps(present, ensure_ascii=False)}'
        )
        parsed = _extract_json(newsroom_chat(prompt, json_mode=True)) or {}
        entry = {k: _strip_wrapping(str(parsed.get(k) or '')) for k in present}
        for key, value in present.items():
            if not entry.get(key):
                entry[key] = translate_text(value, source, target)
        out[target] = entry
    return out


def transcribe_audio(path: str, *, language: str = '') -> dict:
    """Speech-to-text for audio reports via Groq Whisper. Raises AiUnavailable."""
    api_key = (getattr(settings, 'GROQ_API_KEY', '') or '').strip()
    if not api_key:
        raise AiUnavailable('Voice transcription is not configured on the server.')
    import uuid as _uuid
    boundary = _uuid.uuid4().hex
    fields = {
        'model': getattr(settings, 'NEWSROOM_WHISPER_MODEL', '') or 'whisper-large-v3',
        'response_format': 'verbose_json',
    }
    lang = (language or '').split('-')[0].lower()
    if lang:
        fields['language'] = lang
    parts = []
    for key, value in fields.items():
        parts.append(f'--{boundary}\r\nContent-Disposition: form-data; name="{key}"\r\n\r\n{value}\r\n'.encode())
    with open(path, 'rb') as fh:
        audio = fh.read()
    name = path.rsplit('/', 1)[-1]
    parts.append(
        f'--{boundary}\r\nContent-Disposition: form-data; name="file"; filename="{name}"\r\n'
        'Content-Type: application/octet-stream\r\n\r\n'.encode() + audio + b'\r\n'
    )
    parts.append(f'--{boundary}--\r\n'.encode())
    req = urllib.request.Request(
        'https://api.groq.com/openai/v1/audio/transcriptions',
        data=b''.join(parts),
        headers={
            'Authorization': f'Bearer {api_key}',
            'Content-Type': f'multipart/form-data; boundary={boundary}',
            'User-Agent': 'LocalNewsBreaker/1.0',
        },
        method='POST',
    )
    try:
        with urllib.request.urlopen(req, timeout=180) as resp:
            data = json.loads(resp.read().decode())
    except (urllib.error.URLError, TimeoutError, json.JSONDecodeError, OSError) as exc:
        logger.warning('Whisper transcription failed: %s', exc)
        raise AiUnavailable('Could not transcribe this recording — try a shorter or clearer clip.') from exc
    detected = str(data.get('language') or '').strip().lower()
    by_name = {name.split(' ')[0].lower(): code for code, name in LANGUAGE_NAMES.items()}
    return {
        'text': (data.get('text') or '').strip(),
        'language': by_name.get(detected, detected[:5]) or lang,
        'duration': data.get('duration'),
    }


def writing_assist(action: str, *, title: str, body: str, language: str) -> dict:
    lang = language_name(language)
    story = f'Headline: {title}\n\nStory:\n{body[:6000]}'
    if action == 'headline':
        prompt = (
            f'Suggest 5 short, accurate, non-clickbait newspaper headlines in {lang} for this story. '
            'Respond with JSON only: {"suggestions": ["...", "..."]}\n\n' + story
        )
        parsed = _extract_json(newsroom_chat(prompt, json_mode=True)) or {}
        items = [str(s).strip() for s in parsed.get('suggestions') or [] if str(s).strip()]
        return {'result': items[0] if items else '', 'suggestions': items[:5]}
    if action == 'tags':
        prompt = (
            f'Give 3 to 8 short topic tags in {lang} for this news story (people, places, topics). '
            'Respond with JSON only: {"tags": ["...", "..."]}\n\n' + story
        )
        parsed = _extract_json(newsroom_chat(prompt, json_mode=True)) or {}
        tags = [str(t).strip().lstrip('#') for t in parsed.get('tags') or [] if str(t).strip()]
        return {'result': ', '.join(tags[:8]), 'suggestions': tags[:8]}
    prompts = {
        'summary': f'Write a one-sentence subhead (max 30 words) in {lang} that summarises this story neutrally. Return only the sentence.',
        'proofread': f'Proofread this news story in {lang}. Fix spelling, grammar and punctuation, keep the meaning, facts, quotes and paragraph breaks. Return only the corrected story text.',
        'blog': f'Rewrite this news story as an engaging blog post in {lang} with a short intro, 2-4 subheadings and a closing line. Keep every fact. Return only the blog post text.',
        'social': f'Write a short social media post (max 280 characters) in {lang} announcing this story, with 2 relevant hashtags. Return only the post.',
        'expand': f'Turn these reporter notes into a clear news story in {lang} using the inverted pyramid: lead paragraph (who, what, when, where), then details. Do not invent facts, names or numbers. Return only the story.',
    }
    text = _strip_wrapping(newsroom_chat(
        prompts[action] + ' Use plain text only: no markdown, no asterisks, no notes.\n\n' + story,
    ))
    return {'result': text, 'suggestions': []}
