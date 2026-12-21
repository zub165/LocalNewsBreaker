import math
from typing import Any


def calc_concrete_slab(length: float, width: float, thickness: float) -> dict[str, Any]:
    volume_cuft = length * width * (thickness / 12)
    volume_cy = volume_cuft / 27
    return {
        'shape': 'slab',
        'inputs': {'length_ft': length, 'width_ft': width, 'thickness_in': thickness},
        'volume_cubic_feet': round(volume_cuft, 2),
        'volume_cubic_yards': round(volume_cy, 2),
        'estimated_bags_60lb': round(volume_cy * 54, 1),
        'estimated_bags_80lb': round(volume_cy * 42, 1),
    }


def calc_concrete_cylinder(radius: float, height: float) -> dict[str, Any]:
    volume_cuft = math.pi * (radius ** 2) * height
    volume_cy = volume_cuft / 27
    return {
        'shape': 'cylinder',
        'inputs': {'radius_ft': radius, 'height_ft': height},
        'volume_cubic_feet': round(volume_cuft, 2),
        'volume_cubic_yards': round(volume_cy, 2),
        'estimated_bags_60lb': round(volume_cy * 54, 1),
        'estimated_bags_80lb': round(volume_cy * 42, 1),
    }


def calc_concrete_footing(length: float, width: float, depth: float) -> dict[str, Any]:
    volume_cuft = length * width * depth
    volume_cy = volume_cuft / 27
    return {
        'shape': 'footing',
        'inputs': {'length_ft': length, 'width_ft': width, 'depth_ft': depth},
        'volume_cubic_feet': round(volume_cuft, 2),
        'volume_cubic_yards': round(volume_cy, 2),
        'estimated_bags_60lb': round(volume_cy * 54, 1),
        'estimated_bags_80lb': round(volume_cy * 42, 1),
    }


def calc_lumber_board_feet(thickness: float, width: float, length: float, pieces: int = 1) -> dict[str, Any]:
    bdft = (thickness * width * length / 12) * pieces
    return {
        'inputs': {'thickness_in': thickness, 'width_in': width, 'length_ft': length, 'pieces': pieces},
        'board_feet': round(bdft, 2),
        'volume_cubic_feet': round(bdft / 12, 3),
    }


def calc_lumber_linear_feet(board_feet: float, thickness: float, width: float) -> dict[str, Any]:
    linear = (board_feet * 12) / (thickness * width)
    return {
        'inputs': {'board_feet': board_feet, 'thickness_in': thickness, 'width_in': width},
        'linear_feet': round(linear, 2),
    }


def calc_roof_pitch(rise: float, run: float = 12) -> dict[str, Any]:
    pitch_ratio = rise / run
    pitch_deg = math.degrees(math.atan(pitch_ratio))
    pitch_percent = pitch_ratio * 100
    return {
        'inputs': {'rise_in': rise, 'run_in': run},
        'pitch': f'{rise}/{run}',
        'pitch_degrees': round(pitch_deg, 1),
        'pitch_percent': round(pitch_percent, 1),
        'slope_factor': round(math.sqrt(run ** 2 + rise ** 2) / run, 4),
    }


def calc_roof_area(building_length: float, building_width: float, roof_pitch_rise: float, roof_pitch_run: float = 12, overhang_ft: float = 1) -> dict[str, Any]:
    slope_factor = math.sqrt(roof_pitch_run ** 2 + roof_pitch_rise ** 2) / roof_pitch_run
    adjusted_length = building_length + 2 * overhang_ft
    adjusted_width = building_width + 2 * overhang_ft
    roof_area = adjusted_length * adjusted_width * slope_factor
    return {
        'inputs': {
            'building_length_ft': building_length, 'building_width_ft': building_width,
            'pitch': f'{roof_pitch_rise}/{roof_pitch_run}', 'overhang_ft': overhang_ft,
        },
        'roof_area_sqft': round(roof_area, 2),
        'squares': round(roof_area / 100, 2),
        'slope_factor': round(slope_factor, 4),
    }


def calc_drywall(room_length: float, room_width: float, ceiling_height: float, doors: int = 1, windows: int = 2) -> dict[str, Any]:
    wall_perimeter = 2 * (room_length + room_width)
    wall_area = wall_perimeter * ceiling_height
    ceiling_area = room_length * room_width
    door_area = doors * 21
    window_area = windows * 15
    total_area = wall_area + ceiling_area - door_area - window_area
    sheets_4x8 = total_area / 32
    sheets_4x10 = total_area / 40
    sheets_4x12 = total_area / 48
    return {
        'inputs': {
            'room_length_ft': room_length, 'room_width_ft': room_width,
            'ceiling_height_ft': ceiling_height, 'doors': doors, 'windows': windows,
        },
        'total_sqft': round(total_area, 2),
        'sheets_4x8': math.ceil(sheets_4x8),
        'sheets_4x10': math.ceil(sheets_4x10),
        'sheets_4x12': math.ceil(sheets_4x12),
        'estimated_tape_ft': round(total_area * 0.33, 1),
        'estimated_mud_gallons': round(total_area / 100, 1),
        'estimated_screws_lbs': round(total_area * 0.025, 1),
    }


def calc_rebar_weight(diameter: float, length: float, pieces: int = 1) -> dict[str, Any]:
    weight_per_ft = (diameter ** 2) / 533.4 * 490  # steel density approximation
    total_length = length * pieces
    total_weight = weight_per_ft * total_length
    size_map = {0.375: '#3', 0.5: '#4', 0.625: '#5', 0.75: '#6', 0.875: '#7', 1.0: '#8', 1.128: '#9', 1.27: '#10', 1.41: '#11'}
    size = size_map.get(diameter, f'{diameter}"')
    return {
        'inputs': {'diameter_in': diameter, 'length_ft': length, 'pieces': pieces},
        'rebar_size': size,
        'weight_per_ft_lbs': round(weight_per_ft, 3),
        'total_length_ft': round(total_length, 1),
        'total_weight_lbs': round(total_weight, 1),
        'total_weight_tons': round(total_weight / 2000, 3),
    }


def calc_rebar_spacing(length: float, bar_diameter: float, spacing: float, layers: int = 1) -> dict[str, Any]:
    bars_per_layer = math.floor((length * 12) / spacing) + 1
    total_bars = bars_per_layer * layers
    weight_per_ft = (bar_diameter ** 2) / 533.4 * 490
    total_weight = weight_per_ft * length * total_bars
    return {
        'inputs': {
            'length_ft': length, 'bar_diameter_in': bar_diameter,
            'spacing_in': spacing, 'layers': layers,
        },
        'bars_per_layer': bars_per_layer,
        'total_bars': total_bars,
        'total_weight_lbs': round(total_weight, 1),
    }


def calc_paint(length: float, width: float, ceiling_height: float, doors: int = 1, windows: int = 2, coats: int = 2, include_ceiling: bool = True) -> dict[str, Any]:
    wall_perimeter = 2 * (length + width)
    wall_area = wall_perimeter * ceiling_height
    ceiling_area = length * width if include_ceiling else 0
    door_area = doors * 21
    window_area = windows * 15
    net_wall_ceiling = wall_area + ceiling_area - door_area - window_area
    total_area = net_wall_ceiling * coats
    gallons = total_area / 350
    return {
        'inputs': {
            'length_ft': length, 'width_ft': width, 'ceiling_height_ft': ceiling_height,
            'doors': doors, 'windows': windows, 'coats': coats,
        },
        'wall_area_sqft': round(wall_area - door_area - window_area, 1),
        'ceiling_area_sqft': round(ceiling_area, 1) if include_ceiling else 0,
        'total_coat_area_sqft': round(total_area, 1),
        'estimated_gallons': round(gallons, 1),
        'estimated_quarts': round(gallons * 4, 1),
        'recommended_gallons': math.ceil(gallons),
    }


def calc_stair(total_rise: float, desired_rise: float = 7, tread_depth: float = 11) -> dict[str, Any]:
    num_risers = round(total_rise / desired_rise)
    actual_rise = total_rise / num_risers
    num_treads = num_risers - 1
    total_run = num_treads * tread_depth
    stringer_length = math.sqrt((total_rise) ** 2 + (total_run) ** 2)
    return {
        'inputs': {
            'total_rise_in': total_rise, 'desired_rise_in': desired_rise,
            'tread_depth_in': tread_depth,
        },
        'num_risers': num_risers,
        'actual_rise_in': round(actual_rise, 2),
        'num_treads': num_treads,
        'total_run_in': round(total_run, 1),
        'total_run_ft': round(total_run / 12, 2),
        'stringer_length_ft': round(stringer_length / 12, 2),
        'notes': [] if (7 <= actual_rise <= 8) else ['Rise outside typical 7-8 inch range — adjust if needed.'],
    }


def calc_area_rectangle(length: float, width: float) -> dict[str, Any]:
    area = length * width
    perimeter = 2 * (length + width)
    return {
        'shape': 'rectangle',
        'inputs': {'length_ft': length, 'width_ft': width},
        'area_sqft': round(area, 2),
        'area_sqyd': round(area / 9, 2),
        'perimeter_ft': round(perimeter, 2),
    }


def calc_area_circle(radius: float) -> dict[str, Any]:
    area = math.pi * radius ** 2
    circumference = 2 * math.pi * radius
    return {
        'shape': 'circle',
        'inputs': {'radius_ft': radius},
        'area_sqft': round(area, 2),
        'area_sqyd': round(area / 9, 2),
        'circumference_ft': round(circumference, 2),
    }


def calc_area_triangle(base: float, height: float) -> dict[str, Any]:
    area = 0.5 * base * height
    return {
        'shape': 'triangle',
        'inputs': {'base_ft': base, 'height_ft': height},
        'area_sqft': round(area, 2),
        'area_sqyd': round(area / 9, 2),
    }


def calc_area_trapezoid(base1: float, base2: float, height: float) -> dict[str, Any]:
    area = 0.5 * (base1 + base2) * height
    return {
        'shape': 'trapezoid',
        'inputs': {'base1_ft': base1, 'base2_ft': base2, 'height_ft': height},
        'area_sqft': round(area, 2),
        'area_sqyd': round(area / 9, 2),
    }
