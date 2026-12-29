import copy
import json
import unittest
from pathlib import Path

from scope_guard import validate


class ScopeGuardTest(unittest.TestCase):
    def setUp(self):
        self.policy = json.loads(Path('tools/scope_policy.json').read_text())

    def test_player_and_dependencies_are_blocked(self):
        for filename in ['lib/widgets/cinema_player.dart', 'pubspec.lock',
                         'framework/media/Cargo.toml', '.github/workflows/android.yml',
                         'lib/services/stream_resolver.dart', 'windows/runner/main.cpp']:
            self.assertIsNotNone(validate(filename, b'old', b'new', self.policy, 'all'))

    def test_design_cannot_modify_voice_or_reactions(self):
        for filename in ['lib/services/party_media.dart', 'lib/state/app_state.dart']:
            self.assertIsNotNone(validate(filename, b'old', b'new', self.policy, 'design'))

    def test_allowed_chat_file_cannot_issue_player_commands(self):
        for added in [b'app.togglePlayback();', b'room.playing = false;',
                      b'import "stream_resolver.dart";']:
            self.assertIsNotNone(validate('lib/widgets/chat_panel.dart', b'', added, self.policy, 'design'))

    def test_dock_edits_cannot_modify_player(self):
        before = b'player\nclass _SocialDock extends old\nclass _Timeline extends queue'
        after = before.replace(b'extends old', b'extends new')
        self.assertIsNone(validate('lib/soul_night/cinema.dart', before, after, self.policy, 'design'))
        self.assertIsNotNone(validate('lib/soul_night/cinema.dart', before, after.replace(b'player', b'changed'), self.policy, 'design'))

    def test_missing_or_duplicated_markers_fail_closed(self):
        for after in [b'', b'class _SocialDock extends class _SocialDock extends class _Timeline extends']:
            self.assertIsNotNone(validate('lib/soul_night/cinema.dart', b'old', after, self.policy, 'design'))

    def test_reactions_do_not_grant_playback_permission(self):
        before = b'playback\n  void _toggleActor(old\n  void sendMessage(chat\n      case \'reaction\': old\n      case \'playback\': sync'
        after = before.replace(b'Actor(old', b'Actor(new')
        self.assertIsNone(validate('lib/state/app_state.dart', before, after, copy.deepcopy(self.policy), 'all'))
        self.assertIsNotNone(validate('lib/state/app_state.dart', before, after.replace(b' sync', b' changed'), copy.deepcopy(self.policy), 'all'))

    def test_windows_reaction_boundary_keeps_platform_playback_frozen(self):
        before = b'player\n  final _pendingReactions = old\n  void sendMessage(chat\n      case \'reaction\': old\n      case \'playback\': sync'
        after = before.replace(b'= old', b'= new')
        self.assertIsNone(validate('lib/state/app_state.dart', before, after, self.policy, 'all', 'windows'))
        self.assertIsNotNone(validate('lib/state/app_state.dart', before, after.replace(b' sync', b' changed'), self.policy, 'all', 'windows'))

    def test_voice_framing_tests_are_voice_only(self):
        filename = 'android/app/src/test/kotlin/app/watchto/watchto/VoiceFramesTest.kt'
        self.assertIsNotNone(validate(filename, b'', b'test', self.policy, 'design'))
        self.assertIsNone(validate(filename, b'', b'test', self.policy, 'voice'))


if __name__ == '__main__':
    unittest.main()
