import os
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


if __name__ == '__main__':
    unittest.main()
