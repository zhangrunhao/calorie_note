import json
import unittest
from copy import deepcopy
from decimal import Decimal
from pathlib import Path

import snapshot
from convert import audit, convert

SOURCE = Path(__file__).with_name('fixtures') / 'source.json'
EXPECTED = Path(__file__).resolve().parents[2] / 'apps/ios/CalorieNoteTests/Fixtures/notion-v1.json'
STAMP = 1797595200000


def fixed(data):
    identifiers = (f'00000000-0000-4000-8000-{n:012}' for n in range(1, 100))
    return convert(data, STAMP, identifiers.__next__)


def extra_portion(data, kcal):
    data['foods'][1].update(name='牛奶500ml', dayIds=['d3'], kcal=kcal, category='牛奶')
    data['days'][2]['foodIds'].append('f2')
    data['coverage']['linkCount'] += 1
    if kcal is not None:
        data['days'][2]['totalKcal'] += kcal


class ConvertTests(unittest.TestCase):
    def setUp(self):
        self.data = snapshot.read_snapshot(SOURCE)

    def test_contract(self):
        expected = json.loads(EXPECTED.read_bytes())
        result = fixed(self.data)
        self.assertEqual(result, expected)
        canonical = json.dumps(expected, separators=(',', ':'), ensure_ascii=False).encode()
        self.assertEqual(snapshot.encode(result), canonical)
        self.assertNotEqual(result['createdAt'], self.data['capturedAt'])

    def test_links_and_notes(self):
        out = fixed(self.data)
        self.assertEqual(out['templates'], [])
        self.assertEqual(len({entry['id'] for entry in out['entries']}), 3)
        self.assertEqual([row['note'] for row in out['details']],
                         ['原备注\n酒精咖啡茶：原文', '酒精咖啡茶：茶', '仅原备注'])
        self.assertEqual(out['rules'][0]['effectiveDate'], '2026-12-07')
        self.assertEqual([w['weightG'] for w in out['weights']], [61230, 62100])

    def test_same_day_repetitions_are_independent(self):
        extra_portion(self.data, 150)
        rows = [r for r in fixed(self.data)['entries'] if r['recordDate'] == '2026-12-08']
        self.assertEqual(len({r['id'] for r in rows}), 2)
        self.assertEqual(sum(r['kcal'] for r in rows), 300)
        with self.assertRaises(snapshot.Invalid):
            convert(self.data, STAMP, lambda: '00000000-0000-4000-8000-000000000001')

    def test_unknown_zero_and_partial(self):
        for kcal, total in [(None, 0), (None, None), (0, 0), (150, 150)]:
            data = deepcopy(self.data)
            data['foods'][0]['kcal'] = kcal
            for day in data['days'][2:]:
                day['totalKcal'] = total
            extra_portion(data, None)
            self.assertEqual([r['kcal'] for r in fixed(data)['entries']], [kcal, kcal, kcal, None])
        self.data['foods'][0].update(name='  ', category=None)
        self.assertIsNone(fixed(self.data)['entries'][0]['name'])
        self.data['foods'][0]['name'] = '  牛奶500ml  '
        self.assertEqual(fixed(self.data)['entries'][0]['name'], '  牛奶500ml  ')

    def test_enums(self):
        labels = ['正餐', '水果', '零食', '饮料', '聚会', '夜宵', '正餐-加餐', '牛奶', None]
        codes = ['meal', 'fruit', 'snack', 'drink', 'party', 'late_night', 'extra_meal', 'milk', None]
        for label, code in zip(labels, codes, strict=True):
            self.data['foods'][0]['category'] = label
            self.assertEqual(fixed(self.data)['entries'][0]['categoryCode'], code)
        for number, value in enumerate(['极差', '差', '一般', '好', '极好'], 1):
            self.data['days'][0]['sleep'] = value
            result = fixed(self.data)
            self.assertEqual(result['details'][0]['sleepQuality'], number)
            self.assertEqual(result['rules'][0]['effectiveDate'], '2026-12-06')

    def test_reject_bad_values(self):
        for key, value in [('morningKg', 0), ('nightKg', -1), ('nightKg', Decimal('60.001')),
                           ('sleep', '未知'), ('totalKcal', 9), ('morningKg', Decimal('1.00000000000000000000000000001'))]:
            data = deepcopy(self.data)
            data['days'][1][key] = value
            with self.subTest(key=key), self.assertRaises(snapshot.Invalid):
                fixed(data)
        for fields in [{'kcal': -1}, {'kcal': Decimal('1.1')}, {'kcal': 2**63}, {'category': '其他'},
                       {'name': '  ', 'kcal': None}]:
            data = deepcopy(self.data)
            data['foods'][0].update(fields)
            with self.subTest(fields=fields), self.assertRaises(snapshot.Invalid):
                fixed(data)
        for key in ('dayIds', 'linksComplete'):
            data = deepcopy(self.data)
            del data['foods'][0][key]
            with self.assertRaises(snapshot.Invalid):
                fixed(data)

    def test_reconcile_days(self):
        extra_portion(self.data, 0)
        for table, field, value in [('entries', 'name', '另一份'), ('weights', 'tagCode', 'night'),
                                    ('details', 'note', '不同'), ('rules', 'targetKcal', 2100),
                                    ('preferences', 'defaultWeightTag', 'night'), ('entries', 'createdAt', 9)]:
            out = fixed(self.data)
            row = out[table] if table == 'preferences' else out[table][0]
            row[field] = value
            with self.subTest(table=table), self.assertRaises(snapshot.Invalid):
                audit(self.data, out)
        out = fixed(self.data)
        out['entries'].pop()
        with self.assertRaises(snapshot.Invalid):
            audit(self.data, out)
        self.data['days'][2]['totalKcal'] = None
        with self.assertRaises(snapshot.Invalid):
            fixed(self.data)

    def test_equal_calorie_swap_is_not_balanced(self):
        extra_portion(self.data, 150)
        self.data['foods'][1]['name'] = '不同的食物'
        result = fixed(self.data)
        first, second = result['entries'][1], result['entries'][-1]
        first['recordDate'], second['recordDate'] = second['recordDate'], first['recordDate']
        with self.assertRaises(snapshot.Invalid):
            audit(self.data, result)

    def test_no_business_dates(self):
        self.data.update(days=self.data['days'][:1], foods=[])
        self.data['coverage'].update(dayCount=1, foodCount=0, linkCount=0)
        with self.assertRaises(snapshot.Invalid):
            fixed(self.data)
