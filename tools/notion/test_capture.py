import unittest
from copy import deepcopy
from decimal import Decimal
from uuid import UUID

import capture
import snapshot
from test_convert import SOURCE, fixed


def uid(n):
    return str(UUID(int=n))


DAYS, FOODS = uid(100), uid(200)
DAY_FIELDS = {'Date': 'date', 'Food log': 'relation', 'Total Calorie': 'rollup',
              'Morning Weight': 'number', 'Night Weight': 'number', 'Sleep Status': 'select',
              'Work out': 'rich_text', '备注': 'rich_text', '酒精咖啡茶': 'rich_text'}
FOOD_FIELDS = {'摄入日期': 'relation', '名称': 'title', '卡路里数': 'number', '类型': 'select'}


def definitions():
    result = {}
    for source, title, fields in [(DAYS, 'Life Dashboard', DAY_FIELDS), (FOODS, 'Food Log', FOOD_FIELDS)]:
        props = {name: {'type': kind, 'id': f'p{i}', kind: {}} for i, (name, kind) in enumerate(fields.items())}
        result[source] = {'id': source, 'object': 'data_source', 'in_trash': False,
                          'title': [{'plain_text': title}], 'properties': props}
    days, foods = result[DAYS]['properties'], result[FOODS]['properties']
    foods['卡路里数']['id'] = 'k%3A'
    days['Total Calorie']['rollup'] = {'function': 'sum', 'relation_property_id': 'p1', 'rollup_property_id': 'k:'}
    days['Food log']['relation'] = {'type': 'dual_property', 'data_source_id': FOODS,
                                    'dual_property': {'synced_property_id': 'p0'}}
    foods['摄入日期']['relation'] = {'type': 'dual_property', 'data_source_id': DAYS,
                                  'dual_property': {'synced_property_id': 'p1'}}
    return result


def page(source, n, values):
    fields = DAY_FIELDS if source == DAYS else FOOD_FIELDS
    when = f'2026-10-{n:02}T12:00:00.000Z'
    props = {}
    for i, (name, kind) in enumerate(fields.items()):
        value = values.get(name)
        if kind == 'date':
            value = {'start': value, 'end': None, 'time_zone': None}
        elif kind == 'relation':
            value = [{'id': uid(x)} for x in value]
        elif kind in ('title', 'rich_text'):
            value = [{'plain_text': value}] if value else []
        elif kind == 'select' and value:
            value = {'name': value}
        elif kind == 'rollup':
            value = {'function': 'sum', 'type': 'number', 'number': value}
        props[name] = {'id': 'k%3A' if name == '卡路里数' else f'p{i}', 'type': kind, kind: value}
        if kind == 'relation':
            props[name]['has_more'] = False
    return {'object': 'page', 'id': uid(n), 'properties': props, 'parent': {'data_source_id': source},
            'in_trash': False, 'is_archived': n == 4, 'created_time': when, 'last_edited_time': when}


def batch(items, cursor=None, status='complete'):
    return {'object': 'list', 'results': items, 'has_more': cursor is not None, 'next_cursor': cursor,
            'request_status': {'type': status, 'incomplete_reason': 'query_result_limit_reached'}}


def item_batch(prop, items, cursor=None):
    kind = prop['type']
    results = [{'type': kind, kind: v, 'object': 'property_item'} for v in items]
    return {**batch(results, cursor), 'type': 'property_item', 'property_item': prop}


class Workspace:
    def __init__(self):
        self.schema = definitions()
        self.rows = {
            DAYS: [page(DAYS, i, {'Date': f'2026-12-{i + 5:02}', 'Food log': [6] if i >= 3 else [],
                                  'Total Calorie': [0, None, 150, 150, 150][i-1],
                                  **fields}) for i, fields in enumerate([
                                      {}, {'Morning Weight': Decimal('61.23'), 'Night Weight': Decimal('62.1')},
                                      {'Sleep Status': '好', 'Work out': '散步', '备注': '原备注', '酒精咖啡茶': '原文'},
                                      {'酒精咖啡茶': '茶'}, {'备注': '仅原备注'}], 1)],
            FOODS: [page(FOODS, 6, {'名称': '牛奶500ml', '类型': '牛奶', '摄入日期': [3, 4, 5], '卡路里数': 150}),
                    page(FOODS, 7, {'名称': 'unlinked private text', '摄入日期': [], '卡路里数': -1})],
        }
        self.rows[DAYS][2]['properties']['备注']['rich_text'] = [{'plain_text': '原'}, {'plain_text': '备注'}]
        self.scans = {DAYS: 0, FOODS: 0}
        self.changed = False

    def __call__(self, path, params=(), body=None):
        parts = path.split('/')
        if body is None and parts[:2] == ['v1', 'data_sources'] and len(parts) == 3:
            return deepcopy(self.schema[parts[2]])
        if body is not None and parts[:2] == ['v1', 'data_sources'] and parts[3:] == ['query']:
            source = parts[2]
            fields = DAY_FIELDS if source == DAYS else FOOD_FIELDS
            if body['archive_status'] != 'all' or {v for k, v in params if k == 'filter_properties'} != set(fields):
                raise AssertionError('wrong scope')
            if 'start_cursor' not in body:
                self.scans[source] += 1
                rows = deepcopy(self.rows[source][:1])
                if self.changed and self.scans[source] > 1:
                    rows[0]['last_edited_time'] = '2026-12-19T12:00:00.000Z'
                return batch(rows, 'second')
            if body['start_cursor'] == 'second':
                return batch(deepcopy(self.rows[source][1:]))
        if body is None and parts[:2] == ['v1', 'pages'] and parts[3] == 'properties':
            row = next(r for rows in self.rows.values() for r in rows if r['id'] == parts[2])
            prop = next(p for p in row['properties'].values() if p['id'] == parts[4])
            return item_batch(prop, [] if prop['type'] == 'rollup' else prop[prop['type']])
        raise AssertionError('unregistered request')

    def run(self):
        return capture.capture(DAYS, FOODS, self, lambda: 1797595100000)


class CaptureTests(unittest.TestCase):
    def test_capture_matches_fixture(self):
        workspace = Workspace()
        result = workspace.run()
        expected = snapshot.read_snapshot(SOURCE)
        self.assertEqual(result, expected)
        self.assertEqual(workspace.scans, {DAYS: 2, FOODS: 2})
        self.assertEqual(fixed(result), fixed(expected))
        self.assertNotIn(b'private', snapshot.encode(result))

    def test_read_only_source(self):
        for field in ('Date', 'Food log', 'Total Calorie'):
            workspace = Workspace()
            prop = workspace.schema[DAYS]['properties'][field]
            prop[prop['type']] = {}
            if field == 'Date':
                prop['type'] = 'formula'
            with self.assertRaises(snapshot.Invalid):
                workspace.run()
        workspace = Workspace()
        workspace.rows[FOODS][1]['in_trash'] = True
        self.assertEqual(workspace.run()['coverage']['foodCount'], 1)

    def test_source_changed(self):
        workspace = Workspace()
        workspace.changed = True
        with self.assertRaises(snapshot.Invalid):
            workspace.run()
        workspace = Workspace()
        workspace.rows[FOODS][0]['properties']['摄入日期']['relation'][0]['id'] = uid(1)
        with self.assertRaises(snapshot.Invalid):
            workspace.run()

    def test_query_pages(self):
        rows = Workspace().rows[DAYS]
        for malformed in (batch(rows, 'loop'), {**batch(rows), 'has_more': True}, batch([rows[0], rows[0]]),
                          batch([{'object': 'page', 'id': uid(1)}]), batch(rows, status='incomplete')):
            def bad(*args, value=malformed, **kwargs):
                return value
            with self.assertRaises(snapshot.Invalid):
                capture.read_table(bad, DAYS, DAY_FIELDS)

    def test_truncated_query_restarts_disjoint_windows(self):
        rows = Workspace().rows[DAYS]
        calls = []

        def split(path, params, body):
            calls.append(body)
            if len(calls) == 1:
                return batch(rows[:3], status='incomplete')
            if len(calls) == 2:
                return batch(rows[:2])
            return batch(rows[2:])

        result = capture.read_table(split, DAYS, DAY_FIELDS)
        self.assertEqual(result, rows)
        pivot = rows[2]['created_time']
        self.assertEqual(calls[1]['filter']['created_time'], {'before': pivot})
        self.assertEqual(calls[2]['filter']['created_time'], {'on_or_after': pivot})

    def test_split_cannot_lose_already_observed_rows(self):
        rows = Workspace().rows[DAYS]
        replies = iter([batch(rows[:3], status='incomplete'), batch(rows[:1]), batch(rows[2:])])
        with self.assertRaises(snapshot.Invalid):
            capture.read_table(lambda *_: next(replies), DAYS, DAY_FIELDS)

    def test_relation_reread_cannot_shrink_to_empty(self):
        row = Workspace().rows[FOODS][0]
        prop = row['properties']['摄入日期']
        prop['has_more'] = True
        with self.assertRaises(snapshot.Invalid):
            capture.property_value(lambda *_: item_batch(prop, []), row, '摄入日期')

    def test_missing_reference_even_with_same_edit_timestamp(self):
        workspace = Workspace()

        def request(path, params=(), body=None):
            part = workspace(path, params, body)
            if workspace.scans[FOODS] == 2 and body and not body.get('start_cursor'):
                part['results'][0]['properties']['摄入日期']['relation'].clear()
            return part

        with self.assertRaises(snapshot.Invalid):
            capture.capture(DAYS, FOODS, request, lambda: 1)

    def test_text_property_pages(self):
        for source, name in ((DAYS, '备注'), (FOODS, '名称')):
            row = Workspace().rows[source][0]
            prop = row['properties'][name]
            pieces = [{'plain_text': str(i)} for i in range(26)]
            prop[prop['type']] = pieces[:25]
            replies = iter([item_batch(prop, pieces[:16], 'next'), item_batch(prop, pieces[16:])])
            value = capture.property_value(lambda *_, parts=replies: next(parts), row, name)
            self.assertEqual(value, ''.join(str(i) for i in range(26)))

    def test_property_pages(self):
        for source, field in [(DAYS, 'Food log'), (FOODS, '摄入日期')]:
            row = Workspace().rows[source][0]
            prop = row['properties'][field]
            refs = [{'id': uid(i)} for i in range(30)]
            prop.update(relation=refs[:25], has_more=True)

            def request(path, params, body=None, current=prop, items=refs):
                if not params:
                    return item_batch(current, items[:25], 'more')
                self.assertEqual(dict(params), {'start_cursor': 'more'})
                return item_batch(current, items[25:])

            self.assertEqual(capture.property_value(request, row, field), [item['id'] for item in refs])
        row = Workspace().rows[DAYS][0]
        prop = row['properties']['Total Calorie']
        replies = iter([item_batch(prop, [], 'next'), item_batch({**prop, 'rollup': {
            'function': 'sum', 'type': 'number', 'number': 321}}, [])])
        self.assertEqual(capture.property_value(lambda *a: next(replies), row, 'Total Calorie'), 321)
        prop['rollup']['type'] = 'incomplete'
        with self.assertRaises(snapshot.Invalid):
            capture.property_value(lambda *a: item_batch(prop, []), row, 'Total Calorie')
