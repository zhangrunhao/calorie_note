"""The private, offline interchange between capture and conversion (not a backup)."""

import json
from datetime import date
from decimal import Decimal, InvalidOperation
from pathlib import Path

TYPE = 'calorie-note.notion-snapshot'
MAX_INT = 2**63 - 1


class Invalid(ValueError):
    """A fixed error category, never a source value."""


def require(condition, category='schema'):
    if not condition:
        raise Invalid(category)


def _object(pairs):
    result = dict(pairs)
    require(len(pairs) == len(result), 'duplicate-key')
    return result


def _invalid_number(_):
    raise Invalid('number')


def loads(raw: bytes):
    try:
        data = json.loads(raw.decode('utf-8'), object_pairs_hook=_object,
                          parse_float=Decimal, parse_constant=_invalid_number)
        # JSON permits escaped unpaired surrogates; neither the snapshot nor Swift does.
        if b'\\u' in raw:
            json.dumps(data, ensure_ascii=False, default=str).encode('utf-8')
        return data
    except Invalid:
        raise
    except (ValueError, InvalidOperation, RecursionError):
        raise Invalid('json') from None


def encode(value) -> bytes:
    """Emit Decimal as a number, without rounding it through float or quoting it."""
    def token(item):
        if isinstance(item, Decimal):
            require(item.is_finite(), 'number')
            return str(item)
        if isinstance(item, list):
            return '[' + ','.join(token(x) for x in item) + ']'
        if isinstance(item, dict):
            return '{' + ','.join(token(k) + ':' + token(v) for k, v in item.items()) + '}'
        return json.dumps(item, ensure_ascii=False, allow_nan=False)

    return token(value).encode('utf-8')


def keys(obj, fields):
    require(isinstance(obj, dict) and obj.keys() == set(fields.split()))


def civil_day(value):
    require(isinstance(value, str), 'date')
    try:
        day = date.fromisoformat(value)
    except ValueError:
        raise Invalid('date') from None
    require(day.isoformat() == value and not '1582-10-05' <= value <= '1582-10-14', 'date')
    return value


def _fields(row, texts, numbers):
    for field in texts:
        require(row[field] is None or isinstance(row[field], str))
    for field in numbers:
        value = row[field]
        require(value is None or type(value) is int or (isinstance(value, Decimal) and value.is_finite()), 'number')


def _links(rows, field, seen):
    pairs = set()
    for row in rows:
        key, links = row['id'], row[field]
        require(isinstance(key, str) and key.strip() and key not in seen, 'page-id')
        seen.add(key)
        require(row['linksComplete'] is True and isinstance(links, list), 'incomplete')
        for dest in links:
            require(isinstance(dest, str) and (key, dest) not in pairs, 'duplicate-link')
            pairs.add((key, dest))
    return pairs


def validate(data):
    keys(data, 'type version capturedAt coverage days foods')
    require(data['type'] == TYPE and type(data['version']) is int and data['version'] == 1, 'version')
    require(type(data['capturedAt']) is int and 0 <= data['capturedAt'] <= MAX_INT, 'time')
    coverage = data['coverage']
    keys(coverage, 'daysComplete foodsComplete dayCount foodCount linkCount')
    require(coverage['daysComplete'] is True and coverage['foodsComplete'] is True, 'incomplete')
    days, foods = data['days'], data['foods']
    require(isinstance(days, list) and isinstance(foods, list))
    dates = set()
    for day in days:
        keys(day, 'id date foodIds linksComplete totalKcal morningKg nightKg sleep workout note drinksNote')
        value = civil_day(day['date'])
        require(value not in dates, 'duplicate-day')
        dates.add(value)
        _fields(day, ('sleep', 'workout', 'note', 'drinksNote'), ('totalKcal', 'morningKg', 'nightKg'))
    for food in foods:
        keys(food, 'id dayIds linksComplete name kcal category')
        _fields(food, ('name', 'category'), ('kcal',))
        if food['dayIds'] == []:
            require(all(food[k] is None for k in ('name', 'kcal', 'category')), 'unlinked-fields')

    seen = set()
    forward = _links(days, 'foodIds', seen)
    reverse = _links(foods, 'dayIds', seen)
    require(forward == {(day, food) for food, day in reverse}, 'links')
    for field, rows in [('dayCount', days), ('foodCount', foods), ('linkCount', forward)]:
        require(type(coverage[field]) is int and coverage[field] == len(rows), 'count')


def read_snapshot(path: Path) -> dict:
    data = loads(path.read_bytes())
    validate(data)
    return data
