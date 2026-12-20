"""Convert a verified, local Notion snapshot to Calorie Note backup v1. No network."""

from collections import Counter
from decimal import Decimal
from pathlib import Path
from uuid import UUID, uuid4

import files
from snapshot import MAX_INT, keys, read_snapshot, require, validate

CATEGORIES = {
    '正餐': 'meal', '水果': 'fruit', '零食': 'snack', '饮料': 'drink',
    '聚会': 'party', '夜宵': 'late_night', '正餐-加餐': 'extra_meal', '牛奶': 'milk',
}
SLEEP = ('极差', '差', '一般', '好', '极好')
SLOTS = (('morningKg', 'morning'), ('nightKg', 'night'))


def _food(food):
    name, kcal, label = food['name'], food['kcal'], food['category']
    if not name or name.isspace():
        name = None
    require(name is not None or kcal is not None, 'empty-entry')
    if kcal is not None:
        require(0 <= kcal <= MAX_INT and kcal == int(kcal), 'kcal')
        kcal = int(kcal)
    require(label is None or label in CATEGORIES, 'category')
    return name, kcal, CATEGORIES[label] if label is not None else None


def _grams(value):
    # Decimal multiplication with the default precision could round a bad value into range.
    require(Decimal('0.01') <= value <= MAX_INT, 'kg')
    numerator, denominator = value.as_integer_ratio()
    grams, remainder = divmod(numerator * 1000, denominator)
    require(not remainder and grams <= MAX_INT and grams % 10 == 0, 'kg')
    return grams


def _detail(day):
    sleep = day['sleep']
    require(sleep is None or sleep in SLEEP, 'sleep')
    note = day['note'] or None
    if day['drinksNote']:
        note = (note + '\n' if note else '') + '酒精咖啡茶：' + day['drinksNote']
    if not (sleep or day['workout'] or note):
        return None
    return {
        'recordDate': day['date'], 'sleepQuality': SLEEP.index(sleep) + 1 if sleep else None,
        'workoutNote': day['workout'] or None, 'note': note,
        'targetOverrideKcal': None, 'calorieStatsMode': 'auto',
    }


def convert(snapshot, created_at, next_id=uuid4):
    validate(snapshot)
    stamp = {'createdAt': created_at, 'updatedAt': created_at}
    dates = {d['id']: d['date'] for d in snapshot['days']}
    entries, weights, details = [], [], []
    for food in snapshot['foods']:
        if not food['dayIds']:
            continue
        name, kcal, category = _food(food)
        for key in food['dayIds']:
            entries.append({'id': str(next_id()), 'recordDate': dates[key], 'name': name, 'kcal': kcal,
                            'portion': None, 'categoryCode': category, 'note': None, **stamp})
    for day in sorted(snapshot['days'], key=lambda d: d['date']):
        for field, tag in SLOTS:
            if day[field] is not None:
                weights.append({'id': str(next_id()), 'recordDate': day['date'], 'weightG': _grams(day[field]),
                                'tagCode': tag, **stamp})
        detail = _detail(day)
        if detail:
            details.append({**detail, **stamp})

    require(entries or weights or details, 'empty-ledger')
    first = min(row['recordDate'] for group in (entries, weights, details) for row in group)
    result = {
        'type': 'calorie-note.backup', 'version': 1, 'createdAt': created_at,
        'entries': sorted(entries, key=lambda r: r['id']), 'templates': [],
        'weights': sorted(weights, key=lambda r: r['id']), 'details': details,
        'rules': [{'effectiveDate': first, 'targetKcal': 2200, 'thresholdDeltaKcal': 600, **stamp}],
        'preferences': {'id': 1, 'defaultWeightTag': 'morning', 'statsWeightTag': 'morning', **stamp},
    }
    audit(snapshot, result)
    return result


def _from_days(snapshot, stamp):
    """Reconstruct expected multiplicities from the other side, including zero/unknown items."""
    foods = {f['id']: f for f in snapshot['foods']}
    expected, measurements = Counter(), Counter()
    details, dates = [], set()
    for day in sorted(snapshot['days'], key=lambda d: d['date']):
        date = day['date']
        known = []
        for key in day['foodIds']:
            name, kcal, category = _food(foods[key])
            expected[date, name, kcal, category] += 1
            if kcal is not None:
                known.append(kcal)
        total = day['totalKcal']
        require(total == sum(known) if known else total in (None, 0), 'rollup')
        if day['foodIds']:
            dates.add(date)
        for field, tag in SLOTS:
            if day[field] is not None:
                measurements[date, tag, _grams(day[field])] += 1
                dates.add(date)
        detail = _detail(day)
        if detail:
            details.append({**detail, **stamp})
            dates.add(date)

    return expected, measurements, details, dates


def audit(snapshot, backup):
    keys(backup, 'type version createdAt entries templates weights details rules preferences')
    require(backup['type'] == 'calorie-note.backup' and backup['version'] == 1 and backup['templates'] == [])
    time = backup['createdAt']
    require(type(time) is int and 0 <= time <= MAX_INT, 'time')
    stamp = {'createdAt': time, 'updatedAt': time}
    expected, measurements, details, dates = _from_days(snapshot, stamp)
    seen = set()
    actual, weights = Counter(), Counter()
    for table in ('entries', 'weights'):
        for row in backup[table]:
            key = row['id']
            require(isinstance(key, str) and len(key) == 36 and str(UUID(key)) == key.lower(), 'uuid')
            require(key.lower() not in seen, 'duplicate-id')
            seen.add(key.lower())
            require(row['createdAt'] == row['updatedAt'] == time, 'time')
            if table == 'entries':
                keys(row, 'id recordDate name kcal portion categoryCode note createdAt updatedAt')
                require(row['portion'] is None and row['note'] is None, 'entry')
                actual[row['recordDate'], row['name'], row['kcal'], row['categoryCode']] += 1
            else:
                keys(row, 'id recordDate weightG tagCode createdAt updatedAt')
                weights[row['recordDate'], row['tagCode'], row['weightG']] += 1
    require(actual == expected, 'entries')
    require(weights == measurements, 'weights')
    require(backup['details'] == details, 'details')
    require(dates and backup['rules'] == [{'effectiveDate': min(dates), 'targetKcal': 2200,
                                          'thresholdDeltaKcal': 600, **stamp}], 'rules')
    require(backup['preferences'] == {'id': 1, 'defaultWeightTag': 'morning', 'statsWeightTag': 'morning',
                                      **stamp}, 'preferences')


def main(argv=None):
    parser = files.Arguments(prog='convert', allow_abbrev=False, description=__doc__)
    parser.add_argument('--input', required=True, type=Path)

    def offline(args):
        data = read_snapshot(files.input_file(args.input))
        return convert(data, files.now_ms())

    return files.command(parser, argv, offline)


if __name__ == '__main__':
    raise SystemExit(main())
