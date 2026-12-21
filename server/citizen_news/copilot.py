from __future__ import annotations
import math
from typing import Any

REGION_META: dict[str, dict[str, Any]] = {
    'us_gulf': {'label': 'US Gulf Coast', 'risk_weight': 1.15},
    'us_east': {'label': 'US East Coast', 'risk_weight': 1.05},
    'us_west': {'label': 'US West Coast', 'risk_weight': 1.08},
    'midwest': {'label': 'US Midwest', 'risk_weight': 0.95},
    'generic': {'label': 'Generic', 'risk_weight': 1.0},
}

def validate_copilot_params(
    region: str | None, area: str | None, baths: str | None, floors: str | None,
) -> tuple[dict[str, Any] | None, dict[str, Any] | None]:
    details: dict[str, Any] = {}
    if not region or not str(region).strip():
        details['region'] = 'required'
        return None, {'error': 'Bad request', 'code': 'bad_request', 'details': details}
    rk = str(region).strip().lower()
    if rk not in REGION_META:
        details['region'] = f'must be one of: {", ".join(sorted(REGION_META))}'
        return None, {'error': 'Bad request', 'code': 'bad_request', 'details': details}
    try:
        area_f = float(area) if area not in (None, '') else None
    except (TypeError, ValueError):
        details['area'] = 'must be a number'
        return None, {'error': 'Bad request', 'code': 'bad_request', 'details': details}
    if area_f is None:
        details['area'] = 'required'
        return None, {'error': 'Bad request', 'code': 'bad_request', 'details': details}
    if not (10.0 <= area_f <= 50_000.0):
        details['area'] = 'must be between 10 and 50000 (square feet)'
        return None, {'error': 'Bad request', 'code': 'bad_request', 'details': details}
    parsed_ints: dict[str, int] = {}
    for name, raw, lo, hi in (('baths', baths, 0, 20), ('floors', floors, 1, 60)):
        try:
            iv = int(raw) if raw not in (None, '') else None
        except (TypeError, ValueError):
            details[name] = 'must be an integer'
            return None, {'error': 'Bad request', 'code': 'bad_request', 'details': details}
        if iv is None:
            details[name] = 'required'
            return None, {'error': 'Bad request', 'code': 'bad_request', 'details': details}
        if not (lo <= iv <= hi):
            details[name] = f'must be between {lo} and {hi}'
            return None, {'error': 'Bad request', 'code': 'bad_request', 'details': details}
        parsed_ints[name] = iv
    return {'region': rk, 'area': area_f, 'baths': parsed_ints['baths'], 'floors': parsed_ints['floors']}, None

def build_plan(params: dict[str, Any]) -> dict[str, Any]:
    meta = REGION_META[params['region']]
    area = params['area']; baths = params['baths']; floors = params['floors']
    rw = float(meta['risk_weight'])
    base_cost = area * 145.0 + baths * 4_200.0 + floors * 9_800.0
    adjusted = base_cost * rw
    timeline_weeks = max(4, int(math.ceil(floors * 1.2 + baths * 0.8)))
    return {
        'region': params['region'], 'region_label': meta['label'],
        'inputs': {'area_sqft': area, 'baths': baths, 'floors': floors},
        'estimate': {'currency': 'USD', 'low': round(adjusted * 0.88, 2), 'mid': round(adjusted, 2), 'high': round(adjusted * 1.12, 2)},
        'timeline_weeks': timeline_weeks,
        'notes': ['Rule-based placeholder plan (not a construction quote).', 'Add ML / cost tables in a later iteration.'],
    }
