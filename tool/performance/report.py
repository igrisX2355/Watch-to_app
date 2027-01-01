import argparse
from collections import defaultdict
import json
import re
from statistics import median
from math import ceil
from pathlib import Path

SCENARIOS = {
    'keyboard': ['ime.open', 'ime.close'],
    'player': ['player.open', 'player.close'],
    'nested': ['player.open', 'appearance.open', 'appearance.close', 'player.close'],
    'room': ['room.open', 'room.close'],
    'social': ['tab.People', 'tab.Voice', 'tab.Chat', 'picker.open', 'picker.category', 'picker.close'],
    'browse': ['queue.open', 'queue.close', 'search.open', 'search.close'],
    'slow': ['control.slow'],
    'idle': ['idle'],
}


def distribution(samples):
    ordered = sorted(samples)
    return {key: ordered[ceil(len(ordered) * percentile / 100) - 1]
            for key, percentile in [('p50', 50), ('p90', 90), ('p95', 95), ('p99', 99), ('worst', 100)]}


def summarize(raw):
    groups = defaultdict(list)
    markers = defaultdict(list)
    issues = list(raw['errors'])
    if raw['missing']:
        issues.append(f"{raw['missing']} missing frame labels")
    for index, stamp, event, value in raw['events']:
        markers[index].append((stamp, event, value))
        if event in ('paused', 'hidden', 'inactive'):
            issues.append('benchmark lost foreground')
    actions = raw['actions']
    options = raw['options']
    expected = [('startup', 0)] + [
        (name, iteration) for iteration in range(options['repeats'])
        for scenario in options['scenarios'] for name in SCENARIOS[scenario]
    ]
    actual = [(action['name'], action['iteration']) for action in actions if action['name'] != 'menu.open']
    if actual != expected:
        issues.append('incomplete or unexpected action sequence')
    frames = defaultdict(list)
    numbers = set()
    for row in raw['frames']:
        frame = dict(zip(raw['columns'], row, strict=True))
        if not 0 <= frame['action'] < len(actions) or frame['number'] in numbers:
            issues.append('unmatched or duplicate frame')
            continue
        numbers.add(frame['number'])
        frames[frame['action']].append(frame)
    first = {}
    streaks = defaultdict(int)
    for index, action in enumerate(actions):
        name = action['name']
        events = markers[index]
        if 'end' not in action or not frames[index]:
            issues.append(f'{index} {name}: no completed sample')
            continue
        if action['end'] <= action['start'] or (index and actions[index-1].get('end', 0) > action['start']):
            issues.append(f'{index} {name}: invalid action timestamps')
        if name.startswith('ime.'):
            insets = [value for _, event, value in events if event == 'inset']
            if not insets or (insets[-1] > 0) != (name == 'ime.open'):
                issues.append(f'{index} {name}: missing or incorrect final Android inset')
        if name == 'control.slow' and max(frame['ui'] for frame in frames[index]) < 50000:
            issues.append('positive control failed')
        if name.endswith(('.open', '.close')) and not name.startswith('ime.'):
            expected_event = 'push' if name.endswith('.open') else 'pop'
            if not any(event == expected_event for _, event, _ in events):
                issues.append(f'{index} {name}: missing route {expected_event}')
        if name not in ('startup', 'idle', 'ime.close', 'control.slow') and raw['options']['external']:
            if not any(event == 'pointerDown' for _, event, _ in events):
                issues.append(f'{index} {name}: missing pointer')
        phase = 'warm' if action['iteration'] else 'first'
        ordered = sorted(frames[index], key=lambda frame: frame['number'])
        first[index] = ordered[0]
        previous = None
        streak = 0
        for frame in ordered:
            hz = round(frame['hz'], 2)
            if not 0 < hz <= 1000:
                issues.append('unknown refresh rate')
                continue
            key = (name, phase, hz)
            if previous != frame['number'] - 1:
                streak = 0
            previous = frame['number']
            frame['late'] = max(frame['ui'], frame['raster']) > round(1_000_000 / hz)
            streak = streak + 1 if frame['late'] else 0
            streaks[key] = max(streaks[key], streak)
            groups[key].append(frame)
    rows = []
    for (name, phase, hz), group in sorted(groups.items()):
        budget = round(1_000_000 / hz)
        metrics = {column: distribution([frame[column] for frame in group])
                   for column in ['ui', 'raster', 'overhead', 'span']}
        longest = streaks[name, phase, hz]
        late = sum(frame['late'] for frame in group)
        indices = {frame['action'] for frame in group}
        starts = [index for index in indices if round(first[index]['hz'], 2) == hz]
        response = []
        for index in starts:
            frame = first[index]
            elapsed = frame['vsync'] + frame['span'] - actions[index]['start']
            if 0 <= elapsed <= actions[index]['end'] - actions[index]['start'] + 500000:
                response.append(elapsed)
            else:
                issues.append(f'{index} {name}: inconsistent action/frame clocks')
        reasons = []
        if late * 100 >= len(group):
            reasons.append('late >=1%')
        if longest > 1:
            reasons.append('consecutive misses')
        if max(metrics['ui']['p95'], metrics['raster']['p95']) > budget:
            reasons.append('p95 exceeds budget')
        if (name not in ('startup', 'idle', 'ime.close', 'control.slow') and response
                and distribution(response)['p95'] > 2 * budget):
            reasons.append('slow dispatch-to-raster proxy')
        count = len({actions[index]['iteration'] for index in indices})
        rows.append(dict(name=name, phase=phase, hz=hz, budgetUs=budget, samples=len(group),
                         iterations=count, late=late, latePercent=round(100 * late / len(group), 3),
                         longestStreak=longest, metricsUs=metrics, problems=reasons,
                         actionStartToFirstRasterEndUs=distribution(response) if response else None,
                         sufficientlySampled=phase == 'warm' and count >= 30 and len(starts) >= 30))
    if not rows:
        issues.append('no frames')
    return dict(revision=raw['revision'], options=raw['options'], issues=issues, rows=rows,
                presentation='unverified', gpuTime='unverified')


def memory_profile(text, pid, actions):
    rows = []
    fields = {'java': 'Java Heap:', 'native': 'Native Heap:', 'graphics': 'Graphics:',
              'egl': 'EGL mtrack', 'gl': 'GL mtrack', 'pss': 'TOTAL PSS:', 'rss': 'TOTAL RSS:'}
    for block in text.split('Applications Memory Usage')[1:]:
        if f'MEMINFO in pid {pid} [app.watchto.watchto.benchmark]' not in block:
            continue
        stamp = re.search(r'Uptime:\s+(\d+)', block)
        if not stamp:
            continue
        micros = int(stamp[1]) * 1000
        name = next((action['name'] for action in actions
                     if action['start'] <= micros < action.get('end', 0)), 'between actions')
        sample = {key: int(match[1]) for key, label in fields.items()
                  if (match := re.search(r'(?<!\w)' + label + r'\s+(\d+)', block))}
        if 'pss' in sample and 'rss' in sample:
            rows.append(dict(uptimeUs=micros, action=name, **sample))
    stats = {}
    for key in fields:
        values = [row[key] for row in rows if key in row]
        if values:
            stats[key] = dict(median=round(median(values) / 1024, 2), peak=round(max(values) / 1024, 2))
    return dict(samplesKiB=rows, summaryMiB=stats)

def resources(directory):
    info = json.loads((directory / 'device.json').read_text())
    lines = [line.split() for line in (directory / 'resources.txt').read_text().splitlines()]
    if len(lines) < 2 or any(len(line) != 5 for line in lines):
        return {'status': 'insufficient samples'}
    seconds = float(lines[-1][0]) - float(lines[0][0])
    cpu = (int(lines[-1][3]) - int(lines[0][3])) / info['ticks']
    if seconds <= 0 or cpu < 0:
        return {'status': 'invalid sampling window'}
    return dict(samples=len(lines), seconds=round(seconds, 3), cpuPercentOneCore=round(cpu * 100 / seconds, 2),
                peakRssMiB=round(max(int(line[4]) for line in lines) * info['pageSize'] / 1048576, 2),
                deviceGpuHz=sorted({int(line[1]) for line in lines if line[1].isdigit()}),
                batteryDeciC=[int(line[2]) for line in lines if line[2].isdigit()])


def check(summary):
    if summary['issues']:
        return 'INVALID'
    rows = summary['rows']
    if any(row['problems'] for row in rows if row['name'] not in ('control.slow', 'startup')):
        return 'FAIL'
    required = {'menu.open', *(name for scenario in ('keyboard', 'nested', 'room', 'social', 'browse')
                               for name in SCENARIOS[scenario])}
    if not summary['options']['external'] or not required.issubset({row['name'] for row in rows if row['sufficientlySampled']}):
        return 'INCOMPLETE'
    if any(not row['sufficientlySampled'] for row in rows if row['phase'] == 'warm'):
        return 'INCOMPLETE'
    return 'FLUTTER_ONLY'


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('directory', type=Path)
    arguments = parser.parse_args()
    folder = arguments.directory
    raw = json.loads((folder / 'raw.json').read_text())
    summary = summarize(raw)
    summary['resources'] = resources(folder)
    logs = [folder / 'memory.txt'] if (folder / 'memory.txt').exists() else sorted(
        folder.glob('mem-*.txt'), key=lambda path: int(path.stem[4:]))
    if logs:
        pid = json.loads((folder / 'device.json').read_text())['pid']
        summary['memory'] = memory_profile('\n'.join(path.read_text() for path in logs), pid, raw['actions'])
        summary['issues'].append('meminfo diagnostics can perturb timing')
    summary['status'] = check(summary)
    (folder / 'report.json').write_text(json.dumps(summary, indent=2))
    print(summary['status'], summary['issues'])
    print('Action phase Hz frames late% streak UIp95 rasterP95 worstUI worstRaster (us)')
    for row in summary['rows']:
        stats = row['metricsUs']
        print(row['name'], row['phase'], row['hz'], row['samples'], row['latePercent'], row['longestStreak'],
              stats['ui']['p95'], stats['raster']['p95'], stats['ui']['worst'], stats['raster']['worst'])
    raise SystemExit(0 if summary['status'] == 'FLUTTER_ONLY' else 1)
