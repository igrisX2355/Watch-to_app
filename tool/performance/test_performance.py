import io
import os
from pathlib import Path
from tempfile import TemporaryDirectory
from types import SimpleNamespace
import unittest
from unittest.mock import patch

import device
import report


def recording(scenarios, repeats=1):
    raw = dict(revision='fixture', errors=[], missing=0, actions=[], frames=[], events=[],
               options=dict(external=True, scenarios=scenarios, repeats=repeats),
               columns='action number hz scene vsync overhead ui raster span'.split())

    def action(name, iteration):
        index = len(raw['actions'])
        start = 100000 * index
        raw['actions'].append(dict(name=name, iteration=iteration, start=start, end=start + 90000))
        if name.startswith('ime.'):
            raw['events'].append([index, start + 1, 'inset', 400 if name == 'ime.open' else 0])
        elif name.endswith(('.open', '.close')):
            raw['events'].append([index, start + 1, 'push' if name.endswith('.open') else 'pop', 0])
        if name not in ('startup', 'control.slow', 'ime.close'):
            raw['events'].append([index, start, 'pointerDown', start])
        ui = 55000 if name == 'control.slow' else 1000
        raw['frames'].append([index, index * 2, 120, 'scene', start + 200, 20, ui, 1100, ui + 1120])

    action('startup', 0)
    for iteration in range(repeats):
        for scenario in scenarios:
            if scenario in ('player', 'room', 'nested'):
                action('menu.open', iteration)
            for name in report.SCENARIOS[scenario]:
                action(name, iteration)
    return raw


class TimingTest(unittest.TestCase):
    def test_memory_uses_uptime_and_separates_gl_from_egl(self):
        sample = '''Applications Memory Usage (in Kilobytes):
Uptime: 120 Realtime: 70800
** MEMINFO in pid 42 [app.watchto.watchto.benchmark] **
 EGL mtrack 3072
 GL mtrack 1024
 Java Heap: 512
 Graphics: 4096
 TOTAL PSS: 8192 TOTAL RSS: 10240
'''
        text = sample + sample.replace('120 ', '200 ').replace('8192', '4096')
        text += sample.replace('pid 42', 'pid 421') + sample.split('TOTAL')[0]
        memory = report.memory_profile(text, 42, [dict(start=110000, end=150000, name='appearance.close')])
        self.assertEqual([row['action'] for row in memory['samplesKiB']], ['appearance.close', 'between actions'])
        self.assertEqual(memory['summaryMiB']['pss'], dict(median=6, peak=8))
        self.assertEqual(memory['summaryMiB']['gl']['peak'], 1)
        self.assertEqual(memory['summaryMiB']['egl']['peak'], 3)
        self.assertNotIn('native', memory['summaryMiB'])

    def test_only_complete_external_recording_can_clear_flutter_gate(self):
        scenarios = ['keyboard', 'room', 'nested', 'social', 'browse', 'slow']
        raw = recording(scenarios, 31)
        self.assertEqual(report.check(report.summarize(raw)), 'FLUTTER_ONLY')
        raw['options']['external'] = False
        self.assertEqual(report.check(report.summarize(raw)), 'INCOMPLETE')
        self.assertEqual(report.check(report.summarize(recording(scenarios, 30))), 'INCOMPLETE')

    def test_invalid_evidence_cannot_pass(self):
        for defect in ('missing', 'inset', 'push', 'pointerDown', 'inactive', 'duplicate', 'slow', 'partial'):
            with self.subTest(defect=defect):
                raw = recording(['keyboard', 'room', 'slow'])
                if defect == 'missing':
                    raw['missing'] = 1
                elif defect == 'inactive':
                    raw['events'].append([-1, 0, 'inactive', 0])
                elif defect == 'duplicate':
                    raw['frames'].append(raw['frames'][0])
                elif defect == 'slow':
                    raw['frames'][-1][6] = 500
                elif defect == 'partial':
                    raw['actions'].pop()
                    raw['frames'].pop()
                else:
                    raw['events'] = [event for event in raw['events'] if event[2] != defect]
                self.assertEqual(report.check(report.summarize(raw)), 'INVALID')

    def test_streak_crosses_refresh_change_but_not_action_boundary(self):
        raw = recording(['keyboard'])
        raw['frames'][1][6:] = [8500, 1300, 9900]
        raw['frames'][2][6:] = [1500, 9300, 10900]
        raw['frames'].insert(0, [1, 3, 60, 'scene', 117000, 20, 21000, 1000, 22020])
        summary = report.summarize(raw)
        self.assertEqual(report.check(summary), 'FAIL')
        rows = {(row['name'], row['hz']): row for row in summary['rows']}
        self.assertEqual(rows['ime.open', 60]['longestStreak'], 2)
        self.assertIsNone(rows['ime.open', 60]['actionStartToFirstRasterEndUs'])
        self.assertEqual(rows['ime.close', 120]['longestStreak'], 1)

    def test_log_stream_filters_old_input_and_retains_equal_timestamps(self):
        reader, writer = os.pipe()
        with os.fdopen(reader, 'rb') as stream, os.fdopen(writer, 'wb') as output:
            output.write(b'1.500 I flutter: WT_BACK\n2.100 I flutter: WT_TAP 10 20\n')
            output.write(b'2.100 I flutter: WT_BACK\n2.100 I flutter: WT_DONE 0\n')
            output.flush()
            messages = device.messages(stream, 1, 2)
            self.assertEqual([next(messages) for _ in range(3)], ['TAP 10 20', 'BACK', 'DONE 0'])

    def test_synthetic_mode_rejects_input(self):
        with patch.object(device, 'monitor'), patch.object(device, 'messages', return_value=['BACK']), \
                patch.object(device, 'send') as send:
            with self.assertRaises(RuntimeError):
                device.drive(123, 1, 0, False)
            send.assert_not_called()

    def test_ready_only_accepts_benchmark_cache_directories(self):
        self.assertEqual(device.CACHE, '/data/user/0/app.watchto.watchto.benchmark/code_cache')
        for cache in (device.CACHE, f'{device.APP_DIR}/cache', '/data/user/0/app.watchto.watchto/cache',
                      f'{device.CACHE}/../files', f'{device.CACHE}; echo invalid'):
            with self.subTest(cache=cache), patch.object(device, 'monitor'), \
                    patch.object(device, 'messages', return_value=[f'READY {cache}']), \
                    patch.object(device, 'send') as send:
                if cache in (device.CACHE, f'{device.APP_DIR}/cache'):
                    self.assertEqual(device.drive(123, 1, 0, True), cache)
                else:
                    with self.assertRaises(RuntimeError):
                        device.drive(123, 1, 0, True)
                send.assert_not_called()

    def test_retry_only_if_ready_identifies_other_cache(self):
        alternate = f'{device.APP_DIR}/cache'
        for responses, attempts in (([None], 1), ([alternate, None], 2),
                                    ([device.CACHE], 1), ([alternate, device.CACHE], 2)):
            with self.subTest(responses=responses), TemporaryDirectory() as directory, \
                    patch.object(device, 'status', return_value={'level': 80, 'temperature': 320,
                                                                  'Thermal Status': 0, 'saver': 0}), \
                    patch.object(device, 'root', side_effect=['package:/data/app/test.apk', 'hash', 'unlocked', 'yes']), \
                    patch.object(device, 'capture', side_effect=responses) as capture:
                args = SimpleNamespace(out=Path(directory) / 'out', theme='nightscape', tier='auto',
                                       media='none', repeats=1, scenarios='keyboard', synthetic=False)
                if responses[-1] is None:
                    device.run(args)
                else:
                    with self.assertRaises(RuntimeError):
                        device.run(args)
                self.assertEqual([call.args[2] for call in capture.call_args_list],
                                 [device.CACHE, alternate][:attempts])

    def test_startup_failure_is_not_an_input_command(self):
        trace = io.StringIO()
        with patch.object(device, 'monitor'), patch.object(device, 'messages', return_value=['FAILED']), \
                patch.object(device, 'send') as send:
            with self.assertRaisesRegex(RuntimeError, 'startup'):
                device.drive(123, 1, 0, True, trace)
            send.assert_not_called()
            self.assertIn('received FAILED', trace.getvalue())


if __name__ == '__main__':
    unittest.main()
