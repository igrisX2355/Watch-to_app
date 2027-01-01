import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watchto/services/framework_client.dart';
import 'package:watchto/services/party_media.dart';
import 'package:watchto/widgets/windows_diagnostics.dart';

void main() {
  testWidgets(
    'local probes cannot take over an active voice microphone or player',
    (tester) async {
      final api = FrameworkClient(baseUrl: 'https://example.invalid');
      addTearDown(api.dispose);
      final commands = <String>[];
      final media = PartyMedia(
        api,
        () {},
        androidCapture: false,
        nativeCommand: (action, fields) {
          commands.add(action);
          return {};
        },
      )..mic = true;
      await tester.pumpWidget(
        MaterialApp(
          home: WindowsDiagnosticsOverlay(
            media: media,
            enabled: true,
            canTestPlayback: () => false,
            child: const Scaffold(body: Text('Existing application')),
          ),
        ),
      );
      await tester.tap(find.text('Diagnostics'));
      await tester.pump();
      await tester.tap(find.text('Test mic for 15 seconds'));
      await tester.pump();
      expect(find.textContaining('Mute voice'), findsOneWidget);
      expect(commands, isNot(contains('probeInput')));
      await tester.ensureVisible(find.text('Test Automatic'));
      await tester.tap(find.text('Test Automatic'));
      await tester.pump();
      expect(find.textContaining('Leave the current room'), findsOneWidget);
      expect(media.mic, isTrue);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final closePanel in [false, true]) {
    testWidgets(
      'delayed native video opening is cleaned after ${closePanel ? 'close' : 'stop'}',
      (tester) async {
        final api = FrameworkClient(baseUrl: 'https://example.invalid');
        addTearDown(api.dispose);
        final media = PartyMedia(
          api,
          () {},
          androidCapture: false,
          nativeCommand: (action, fields) => {},
        );
        const channel = MethodChannel('watchto/player');
        final opening = Completer<int>();
        final calls = <MethodCall>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              calls.add(call);
              return switch (call.method) {
                'gstOpen' => opening.future,
                _ => null,
              };
            });
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: WindowsDiagnosticsOverlay(
              media: media,
              enabled: true,
              canTestPlayback: () => true,
              child: const Scaffold(body: Text('Existing application')),
            ),
          ),
        );
        await tester.tap(find.text('Diagnostics'));
        await tester.pump();
        await tester.ensureVisible(find.text('Test Automatic'));
        await tester.tap(find.text('Test Automatic'));
        await tester.runAsync(() async {
          final deadline = Stopwatch()..start();
          while (!calls.any((call) => call.method == 'gstOpen')) {
            if (deadline.elapsed > const Duration(seconds: 5))
              fail('native open did not start');
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
        });
        final source = jsonDecode(
          (calls.singleWhere((c) => c.method == 'gstOpen').arguments as List)
                  .first
              as String,
        ) as Map;
        expect(source['uri'], startsWith('http://127.0.0.1:'));
        if (closePanel) {
          await tester.tap(find.byIcon(Icons.close));
        } else {
          await tester.ensureVisible(find.text('Stop test'));
          await tester.tap(find.text('Stop test'));
        }
        await tester.pump();
        opening.complete(73);
        await tester.runAsync(
          () async => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
        expect(
          calls.where((c) => c.method == 'detach').map((c) => c.arguments),
          [
            [73],
          ],
        );
        expect(find.byType(Texture), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'diagnostics tests the selected microphone locally and stops on close',
    (tester) async {
      final api = FrameworkClient(baseUrl: 'https://example.invalid');
      final commands = <(String, Map<String, dynamic>)>[];
      final media = PartyMedia(
        api,
        () {},
        androidCapture: false,
        nativeCommand: (action, fields) {
          commands.add((action, fields));
          return switch (action) {
            'devices' => {
              'inputs': ['Built-in mic', 'TWS mic'],
              'outputs': [],
            },
            'status' => {
              'probe': {
                'phase': 'failed',
                'category': 'ACCESS_DENIED',
                'stage': 'build',
                'code': 0x80070005,
                'callbacks': 0,
                'level': 0,
              },
            },
            _ => {'ok': true},
          };
        },
      );
      media.input = 'Built-in mic';
      addTearDown(api.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: WindowsDiagnosticsOverlay(
            media: media,
            enabled: true,
            canTestPlayback: () => false,
            child: const Scaffold(body: Text('Existing application')),
          ),
        ),
      );
      await tester.tap(find.text('Diagnostics'));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('Windows diagnostics'), findsOneWidget);
      await tester.tap(find.text('Test mic for 15 seconds'));
      await tester.pump();
      expect(
        commands.where((c) => c.$1 == 'probeInput').single.$2['input'],
        'Built-in mic',
      );
      expect(commands.where((c) => c.$1 == 'voice'), isEmpty);
      await tester.pump(const Duration(milliseconds: 251));
      expect(find.textContaining('ACCESS_DENIED at build'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pump();
      expect(commands.where((c) => c.$1 == 'stopProbe'), hasLength(1));
      expect(find.text('Existing application'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
