"""Read two explicitly selected data sources. Tests supply an entirely offline request function."""

import subprocess
import time
from urllib.parse import quote, unquote
from uuid import UUID

import files
import snapshot
from snapshot import Invalid, require

DAY_FIELDS = {
    'Date': 'date', 'Food log': 'relation', 'Total Calorie': 'rollup',
    'Morning Weight': 'number', 'Night Weight': 'number', 'Sleep Status': 'select',
    'Work out': 'rich_text', '备注': 'rich_text', '酒精咖啡茶': 'rich_text',
}
FOOD_FIELDS = {'名称': 'title', '摄入日期': 'relation', '类型': 'select', '卡路里数': 'number'}


def _id(raw):
    require(isinstance(raw, str) and len(raw) in (32, 36), 'page-id')
    try:
        return str(UUID(raw))
    except ValueError:
        raise Invalid('page-id') from None


def _text(items):
    require(isinstance(items, list), 'text')
    return ''.join(item['plain_text'] for item in items)


def _schema(request, source, title, fields):
    data = request(f'v1/data_sources/{source}')
    require(data['object'] == 'data_source' and _id(data['id']) == source and data['in_trash'] is False, 'source')
    require(_text(data['title']) == title, 'source')
    props = data['properties']
    for name, kind in fields.items():
        require(name in props and props[name]['type'] == kind and props[name]['id'], 'field')
    return {key: props[key] for key in fields}


def _definitions(request, day_source, food_source):
    days = _schema(request, day_source, 'Life Dashboard', DAY_FIELDS)
    foods = _schema(request, food_source, 'Food Log', FOOD_FIELDS)
    for prop, source, other in [(days['Food log'], food_source, foods['摄入日期']),
                                (foods['摄入日期'], day_source, days['Food log'])]:
        relation = prop['relation']
        require(relation.get('type') == 'dual_property' and _id(relation['data_source_id']) == source and
                unquote(relation['dual_property']['synced_property_id']) == unquote(other['id']), 'relation')
    # The rollup schema can refer to an unescaped ID even when the field ID is URL-escaped.
    rollup = days['Total Calorie']['rollup']
    require(rollup.get('function') == 'sum' and
            unquote(rollup['relation_property_id']) == unquote(days['Food log']['id']) and
            unquote(rollup['rollup_property_id']) == unquote(foods['卡路里数']['id']), 'rollup')
    return days, foods


def _pages(fetch):
    cursor, used = None, set()
    while True:
        page = fetch(cursor)
        require(page.get('object') == 'list' and isinstance(page.get('results'), list), 'partial')
        require(type(page.get('has_more')) is bool and 'next_cursor' in page, 'cursor')
        cursor = page['next_cursor']
        if page['has_more']:
            require(isinstance(cursor, str) and cursor and cursor not in used, 'cursor')
            used.add(cursor)
        else:
            require(cursor is None, 'cursor')
        yield page
        if cursor is None:
            return


def _window(request, source, fields, start, end):
    params = [('filter_properties', field) for field in fields]
    body = {'archive_status': 'all', 'sorts': [{'timestamp': 'created_time', 'direction': 'ascending'}]}
    bounds = [{'timestamp': 'created_time', 'created_time': {op: value}}
              for op, value in [('on_or_after', start), ('before', end)] if value is not None]
    if bounds:
        body['filter'] = bounds[0] if len(bounds) == 1 else {'and': bounds}

    def fetch(cursor):
        payload = {**body, 'start_cursor': cursor} if cursor else body
        return request(f'v1/data_sources/{source}/query', params, payload)

    rows, capped = [], False
    for part in _pages(fetch):
        status = part.get('request_status', {'type': 'complete'})
        if status['type'] == 'incomplete':
            require(status.get('incomplete_reason') == 'query_result_limit_reached', 'truncation')
            capped = True
        else:
            require(status['type'] == 'complete', 'truncation')
        for row in part['results']:
            require(row.get('object') == 'page' and 'properties' in row and 'in_trash' in row, 'partial')
            require(_id(row['parent']['data_source_id']) == source, 'parent')
            require(row['created_time'] and row['last_edited_time'], 'time')
            rows.append(row)
    return rows, capped


def read_table(request, source, fields):
    """Discard a capped query and re-read both halves; never splice its partial rows."""
    windows = [(None, None)]
    result, observed = {}, set()
    while windows:
        start, end = windows.pop()
        rows, capped = _window(request, source, fields, start, end)
        if capped:
            require(rows, 'truncation')
            observed.update(_id(row['id']) for row in rows if not row['in_trash'])
            pivot = rows[-1]['created_time']
            require((start is None or start < pivot) and (end is None or pivot < end), 'truncation')
            windows.extend([(pivot, end), (start, pivot)])
            continue
        for row in rows:
            require(type(row['in_trash']) is bool, 'partial')
            if row['in_trash']:
                continue
            key = _id(row['id'])
            require(key not in result, 'duplicate-page')
            result[key] = row
    require(observed.issubset(result), 'source-changed')
    return list(result.values())


def _full_property(request, row, prop):
    field = quote(unquote(prop['id']), safe='')
    require(field not in ('', '.', '..'), 'field')
    path = f"v1/pages/{_id(row['id'])}/properties/{field}"
    kind = prop['type']
    values = []
    for page in _pages(lambda cursor: request(path, [('start_cursor', cursor)] if cursor else [])):
        meta = page['property_item']
        require(meta['type'] == kind and unquote(meta['id']) == unquote(prop['id']), 'field')
        if kind == 'rollup':
            if page['has_more']:
                continue
            total = meta['rollup']
            require(total['function'] == 'sum' and total['type'] == 'number', 'rollup')
            return total['number']
        for item in page['results']:
            require(item['type'] == kind, 'field')
            values.append(item[kind])
    return values


def _relation(request, row, prop):
    require(type(prop.get('has_more')) is bool and isinstance(prop['relation'], list), 'relation')
    ids = [_id(item['id']) for item in prop['relation']]
    require(len(set(ids)) == len(ids), 'duplicate-link')
    if not prop['has_more']:
        return ids
    complete = _full_property(request, row, prop)
    if not isinstance(complete, list):
        raise Invalid('relation')
    all_ids = [_id(item['id']) for item in complete]
    require(len(all_ids) > len(ids) and set(ids).issubset(all_ids), 'source-changed')
    return all_ids


def property_value(request, row, name):
    prop = row['properties'][name]
    kind = prop['type']
    value = prop[kind]
    if kind == 'relation':
        return _relation(request, row, prop)
    if kind == 'rollup':
        return _full_property(request, row, prop)
    if kind in ('rich_text', 'title'):
        text = _text(value)
        if len(value) >= 25 or prop.get('has_more'):
            full = _text(_full_property(request, row, prop))
            require(full.startswith(text), 'source-changed')
            text = full
        return text or None
    if kind == 'select':
        return value['name'] if value is not None else None
    if kind == 'date':
        require(isinstance(value, dict) and value.get('end') is None and value.get('time_zone') is None, 'date')
        return snapshot.civil_day(value['start'])
    require(kind == 'number', 'field')
    return value


def _scan(request, source, schema):
    rows = read_table(request, source, schema)
    for row in rows:
        props = row['properties']
        for field, spec in schema.items():
            require(field in props and props[field]['type'] == spec['type'] and
                    unquote(props[field]['id']) == unquote(spec['id']), 'field')
    return rows


def _versions(rows):
    # Visibility or a derived value can change without changing the containing page's timestamp.
    return {_id(row['id']): (row['last_edited_time'], row['is_archived'], row['properties']) for row in rows}


def _links(request, row, field, aliases):
    ids = property_value(request, row, field)
    if not isinstance(ids, list) or not all(key in aliases for key in ids):
        raise Invalid('broken-link')
    return [aliases[key] for key in ids]


def _assemble(request, daily, log):
    day_ids = {_id(row['id']): f'd{i}' for i, row in enumerate(daily, 1)}
    food_ids = {_id(row['id']): f'f{i}' for i, row in enumerate(log, 1)}
    days, foods = [], []
    for row in daily:
        day = {'id': day_ids[_id(row['id'])], 'foodIds': _links(request, row, 'Food log', food_ids)}
        for key, field in [('date', 'Date'), ('totalKcal', 'Total Calorie'), ('morningKg', 'Morning Weight'),
                           ('nightKg', 'Night Weight'), ('sleep', 'Sleep Status'), ('workout', 'Work out'),
                           ('note', '备注'), ('drinksNote', '酒精咖啡茶')]:
            day[key] = property_value(request, row, field)
        days.append(day)
    for row in log:
        links = _links(request, row, '摄入日期', day_ids)
        food = {'id': food_ids[_id(row['id'])], 'dayIds': links}
        for key, field in [('name', '名称'), ('kcal', '卡路里数'), ('category', '类型')]:
            food[key] = property_value(request, row, field) if links else None
        foods.append(food)
    return days, foods


def capture(day_source, food_source, request, now):
    day_source, food_source = _id(day_source), _id(food_source)
    require(day_source != food_source, 'source')
    definitions = _definitions(request, day_source, food_source)
    daily = _scan(request, day_source, definitions[0])
    log = _scan(request, food_source, definitions[1])
    days, foods = _assemble(request, daily, log)
    require(_definitions(request, day_source, food_source) == definitions, 'source-changed')
    for source, schema, original in [(day_source, definitions[0], daily), (food_source, definitions[1], log)]:
        require(_versions(_scan(request, source, schema)) == _versions(original), 'source-changed')
    for row in days + foods:
        row['linksComplete'] = True
    coverage = {'daysComplete': True, 'foodsComplete': True, 'dayCount': len(days), 'foodCount': len(foods),
                'linkCount': sum(len(day['foodIds']) for day in days)}
    data = {'type': snapshot.TYPE, 'version': 1, 'capturedAt': now(),
            'coverage': coverage, 'days': days, 'foods': foods}
    snapshot.validate(data)
    return data


def _ntn(path, params=(), body=None):
    # Paths are built by the three readers, never taken from a response's next_url.
    method = 'GET' if body is None else 'POST'
    args = ['ntn', 'api', path, '--notion-version', '2026-12-01', '-X', method]
    args.extend(f'{key}=={value}' for key, value in params)
    if body is not None:
        require(path.endswith('/query'), 'request')
        args.extend(['--data', '@-'])
    time.sleep(0.35)
    try:
        response = subprocess.run(args, input=snapshot.encode(body) if body is not None else b'',
                                  stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=60, check=False)
    except subprocess.TimeoutExpired:
        raise Invalid('timeout') from None
    require(response.returncode == 0, 'request')
    value = snapshot.loads(response.stdout)
    require(isinstance(value, dict) and value.get('object') != 'error', 'request')
    return value


def main(argv=None):
    parser = files.Arguments(prog='capture', allow_abbrev=False, description=__doc__)
    parser.add_argument('--days-source', required=True, help='Life Dashboard data source UUID')
    parser.add_argument('--foods-source', required=True, help='Food Log data source UUID')
    parser.add_argument('--confirm-read', action='store_true', required=True,
                        help='Only after explicit authorization to read both sources (including archives)')

    def collect(args):
        return capture(args.days_source, args.foods_source, _ntn, files.now_ms)

    return files.command(parser, argv, collect)


if __name__ == '__main__':
    raise SystemExit(main())
