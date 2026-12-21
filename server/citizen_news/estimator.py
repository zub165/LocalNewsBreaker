from __future__ import annotations

import math
from typing import Any

from .copilot import REGION_META, build_plan, validate_copilot_params

QUALITY_MULTIPLIERS = {
    'basic': 0.82,
    'standard': 1.0,
    'premium': 1.28,
    'luxury': 1.55,
}

# 1 Marla ≈ 272.25 sq ft (Pakistan); presets also include common US sizes.
MARLA_SQFT = 272.25

ESTIMATE_PRESETS: dict[str, list[dict[str, Any]]] = {
    'generic': [
        {'id': 'small', 'label': 'Small home', 'marla': 5, 'sqft': round(5 * MARLA_SQFT), 'bedrooms': 2, 'bathrooms': 2},
        {'id': 'medium', 'label': 'Medium home', 'marla': 10, 'sqft': round(10 * MARLA_SQFT), 'bedrooms': 3, 'bathrooms': 3},
        {'id': 'large', 'label': 'Large home', 'marla': 20, 'sqft': round(20 * MARLA_SQFT), 'bedrooms': 4, 'bathrooms': 4},
        {'id': 'us_1500', 'label': '1,500 sq ft', 'marla': None, 'sqft': 1500, 'bedrooms': 3, 'bathrooms': 2},
        {'id': 'us_2500', 'label': '2,500 sq ft', 'marla': None, 'sqft': 2500, 'bedrooms': 4, 'bathrooms': 3},
    ],
    'us_gulf': [
        {'id': 'gulf_1800', 'label': '1,800 sq ft ranch', 'marla': None, 'sqft': 1800, 'bedrooms': 3, 'bathrooms': 2},
        {'id': 'gulf_2800', 'label': '2,800 sq ft two-story', 'marla': None, 'sqft': 2800, 'bedrooms': 4, 'bathrooms': 3},
    ],
    'midwest': [
        {'id': 'mw_1600', 'label': '1,600 sq ft', 'marla': None, 'sqft': 1600, 'bedrooms': 3, 'bathrooms': 2},
        {'id': 'mw_2400', 'label': '2,400 sq ft', 'marla': None, 'sqft': 2400, 'bedrooms': 4, 'bathrooms': 2},
    ],
}

COST_CATEGORIES = (
    ('foundation', 0.14),
    ('structure', 0.22),
    ('roofing', 0.10),
    ('finishing', 0.18),
    ('electrical', 0.08),
    ('plumbing', 0.08),
    ('hvac', 0.12),
    ('misc', 0.08),
)


def get_estimate_presets(region: str | None = None) -> dict[str, Any]:
    rk = (region or 'generic').strip().lower()
    cards = ESTIMATE_PRESETS.get(rk) or ESTIMATE_PRESETS['generic']
    return {
        'region': rk,
        'marla_sqft': MARLA_SQFT,
        'quality_tiers': list(QUALITY_MULTIPLIERS.keys()),
        'presets': cards,
    }


def build_mobile_estimate(
    region: str,
    area_sqft: float,
    quality: str = 'standard',
    floors: int = 1,
    bathrooms: int = 2,
) -> dict[str, Any]:
    params, err = validate_copilot_params(region, str(area_sqft), str(bathrooms), str(floors))
    if err:
        return err
    plan = build_plan(params)
    q = (quality or 'standard').strip().lower()
    q_mult = QUALITY_MULTIPLIERS.get(q, 1.0)
    mid = float(plan['estimate']['mid']) * q_mult
    low = round(mid * 0.88, 2)
    high = round(mid * 1.12, 2)
    mid = round(mid, 2)
    breakdown = []
    for cat, share in COST_CATEGORIES:
        amt = round(mid * share, 2)
        breakdown.append({
            'category': cat,
            'amount': amt,
            'percent': round(share * 100, 1),
            'currency': 'USD',
        })
    return {
        'api_version': 'v1',
        'kind': 'mobile_estimate',
        'inputs': {
            'region': params['region'],
            'area_sqft': area_sqft,
            'quality': q,
            'floors': floors,
            'bathrooms': bathrooms,
        },
        'breakdown': breakdown,
        'totals': {'currency': 'USD', 'low': low, 'mid': mid, 'high': high},
        'timeline_weeks': plan['timeline_weeks'],
        'region_label': plan['region_label'],
        'notes': plan['notes'],
    }


def is_mobile_estimate_payload(data: dict) -> bool:
    if not isinstance(data, dict):
        return False
    if data.get('item_name') and data.get('quantity') is not None:
        return False
    return any(k in data for k in ('area_sqft', 'region', 'quality'))
