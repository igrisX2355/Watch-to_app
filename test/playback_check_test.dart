import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchto/playback_check.dart';
import 'package:watchto/services/stream_resolver.dart';
import 'package:watchto/state/app_state.dart';

void main() {
  for (final online in [false, true]) {
    testWidgets('room service enabled=$online uses the native solo player', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      nativePlayback = true;
      addTearDown(() => nativePlayback = false);
      const server = 'https://example.invalid';
      await tester.pumpWidget(const PlaybackCheck(server: server));
      await tester.tap(
        find.text(online ? 'B · Room service on' : 'A · Room service off'),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final state = tester.widget<AppScope>(find.byType(AppScope)).notifier!;
      expect(state.backendReady, online);
      expect(state.api.baseUrl, online ? server : '');
      expect(state.resolver, isNotNull);
      expect(find.text('What should we call you?'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
