import os
import subprocess
from pathlib import Path

BASE_DIR = Path(__file__).resolve().parent.parent

def get_git_sha() -> str | None:
    env_sha = (os.environ.get('DJANGO_GIT_SHA') or '').strip()
    if env_sha:
        return env_sha[:40]
    try:
        out = subprocess.check_output(
            ['git', '-C', str(BASE_DIR), 'rev-parse', '--short', 'HEAD'],
            stderr=subprocess.DEVNULL, timeout=2,
        )
        return out.decode().strip()[:40]
    except Exception:
        return None

def get_public_git_sha() -> str | None:
    if os.environ.get('DJANGO_HIDE_GIT_SHA', '').lower() in ('1', 'true', 'yes'):
        return None
    return get_git_sha()
