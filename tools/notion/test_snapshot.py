import unittest
from decimal import Decimal
from pathlib import Path

import snapshot

SOURCE = Path(__file__).with_name('fixtures') / 'source.json'


class SnapshotTests(unittest.TestCase):
    def test_snapshot_round_trip(self):
        data = snapshot.read_snapshot(SOURCE)
        self.assertEqual(data['days'][1]['morningKg'], Decimal('61.23'))
        self.assertEqual(snapshot.loads(snapshot.encode(data)), data)
        self.assertEqual(data['coverage']['linkCount'], 3)
        self.assertEqual(data['foods'][1]['dayIds'], [])

    def test_refuse_partial_source(self):
        for key in ('daysComplete', 'foodsComplete', 'dayCount', 'foodCount', 'linkCount'):
            with self.subTest(key=key):
                data = snapshot.read_snapshot(SOURCE)
                data['coverage'][key] = False if key.endswith('Complete') else 0
                with self.assertRaises(snapshot.Invalid):
                    snapshot.validate(data)
        for table in ('days', 'foods'):
            data = snapshot.read_snapshot(SOURCE)
            data[table][-1]['linksComplete'] = False
            with self.assertRaises(snapshot.Invalid):
                snapshot.validate(data)

    def test_links_are_bidirectional(self):
        for change in (['d2', 'd4', 'd5'], ['d3', 'd3', 'd5'], ['d3', 'd4', 'missing'], []):
            data = snapshot.read_snapshot(SOURCE)
            data['foods'][0]['dayIds'] = change
            with self.assertRaises(snapshot.Invalid):
                snapshot.validate(data)
        for change in ({'id': 'd1'}, {'id': 'f1'}, {'foodIds': ['f1', 'f1']}, {'foodIds': ['f2']}):
            data = snapshot.read_snapshot(SOURCE)
            data['days'][2].update(change)
            with self.assertRaises(snapshot.Invalid):
                snapshot.validate(data)

    def test_exact_fields_and_types(self):
        for change in ({'type': 'other'}, {'version': True}, {'version': 2}, {'capturedAt': '1'}, {'extra': 1}):
            data = snapshot.read_snapshot(SOURCE)
            data.update(change)
            with self.assertRaises(snapshot.Invalid):
                snapshot.validate(data)
        for change in ({'date': '2026-12-07'}, {'date': '2025-02-29'}, {'date': '2026-12-01T23:00:00Z'},
                       {'date': None}, {'morningKg': True}, {'linksComplete': 1}, {'foodIds': 'f1'}):
            data = snapshot.read_snapshot(SOURCE)
            data['days'][0].update(change)
            with self.assertRaises(snapshot.Invalid):
                snapshot.validate(data)
        data = snapshot.read_snapshot(SOURCE)
        del data['foods'][1]['kcal']
        with self.assertRaises(snapshot.Invalid):
            snapshot.validate(data)

    def test_strict_json(self):
        for raw in (b'{"nested":{"a":null,"a":1}}', b'\xff', b'{', b'NaN', b'Infinity', b'"\\ud800"'):
            with self.assertRaises(snapshot.Invalid):
                snapshot.loads(raw)


if __name__ == '__main__':
    unittest.main()
