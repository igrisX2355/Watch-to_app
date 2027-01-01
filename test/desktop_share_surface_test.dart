import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watchto/services/framework_client.dart';
import 'package:watchto/services/party_media.dart';
import 'package:watchto/widgets/desktop_share_surface.dart';

class _NativeMedia extends PartyMedia {
  _NativeMedia(FrameworkClient api)
    : super(api, () {}, nativeCommand: (_, _) => {});
  @override
  int get screenSession => 777;
  @override
  Uint8List? frame() => throw StateError('Compressed frames must stay native');
}

void main() {
  const channel = MethodChannel('watchto/player');
  testWidgets(
    'screen frames stay native and only status crosses the platform channel',
    (tester) async {
      final api = FrameworkClient(baseUrl: 'https://fixture.invalid');
      final media = _NativeMedia(api);
      addTearDown(api.dispose);
      final calls = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        calls.add(call);
        if (call.method == 'gstOpen') {
          final source = jsonDecode(call.arguments[0] as String) as Map;
          expect(source['uri'], 'watchto://screen');
          expect(source['screen_session'], 777);
          expect(source['screen'], true);
          return 17;
        }
        if (call.method == 'gstStatus')
          return [
            jsonEncode({'ready': true, 'width': 1920, 'height': 1080}),
          ];
        return null;
      });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );
      await tester.pumpWidget(
        MaterialApp(home: DesktopShareSurface(media: media)),
      );
      await tester.pump();
      for (var tick = 0; tick < 6; tick++) {
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
      }
      expect(calls.where((call) => call.method == 'gstOpen'), hasLength(1));
      expect(calls.where((call) => call.method == 'gstStatus'), hasLength(6));
      expect(find.byType(Texture), findsOneWidget);
      expect(find.text('Waiting for screen…'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(calls.last.method, 'detach');
    },
  );

  testWidgets(
    'disposing while the native surface opens releases the late texture',
    (tester) async {
      final api = FrameworkClient(baseUrl: 'https://fixture.invalid');
      addTearDown(api.dispose);
      final media = _NativeMedia(api);
      final pending = Completer<int>();
      final detached = <int>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        if (call.method == 'gstOpen') return pending.future;
        if (call.method == 'detach') detached.add(call.arguments[0] as int);
        return null;
      });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );
      await tester.pumpWidget(
        MaterialApp(home: DesktopShareSurface(media: media)),
      );
      await tester.pumpWidget(const SizedBox());
      pending.complete(18);
      await tester.pump();
      expect(detached, [18]);
    },
  );
}
