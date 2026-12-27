import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watchto/models/models.dart';
import 'package:watchto/screens/room_screen.dart';
import 'package:watchto/services/mock_service.dart';
import 'package:watchto/state/app_state.dart';
import 'package:watchto/theme/app_theme.dart';
import 'package:watchto/widgets/room_video_surface.dart';

void main() {
  const enabled = bool.fromEnvironment('WATCHTO_RENDER_ROOM');
  testWidgets('render room review frames', skip: !enabled, (tester) async {
    final font = File('/system/fonts/Roboto-Regular.ttf');
    if (font.existsSync()) {
      await (FontLoader('Roboto')
            ..addFont(Future.value(ByteData.sublistView(font.readAsBytesSync()))))
          .load();
    }
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetViewInsets);
    final state = AppState()..setDisplayName('Meera');
    addTearDown(state.dispose);
    state.openRoom(MockService().featuredRoom());
    state.sendMessage('That opening shot!');
    final messages = state.activeRoom!.messages;
    final reference = DateTime(2026, 12, 26, 1, 34, 50);
    final original = messages.last.time;
    var stamped = 0;
    void fixTimestamps() {
      while (stamped < messages.length) {
        final message = messages[stamped];
        final age = original.difference(message.time);
        messages[stamped++] = ChatMessage(
          id: message.id,
          authorId: message.authorId,
          authorName: message.authorName,
          avatarSeed: message.avatarSeed,
          text: message.text,
          time: age.isNegative ? reference : reference.subtract(age),
          isSystem: message.isSystem,
          isOwn: message.isOwn,
          replyTo: message.replyTo,
        )..reactions.addAll(message.reactions);
      }
    }
    fixTimestamps();
    state.addListener(fixTimestamps);

    const frame = ValueKey('review-frame');
    await tester.pumpWidget(RepaintBoundary(
      key: frame,
      child: AppScope(
        state: state,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.dark(),
          home: const RoomScreen(),
        ),
      ),
    ));
    Future<void> capture(String name) async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byKey(frame),
        matchesGoldenFile('${Directory.systemTemp.path}/watchto-$name.png'),
      );
    }

    await capture('portrait-chat');
    await tester.longPress(find.text('That opening shot!'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    await tester.tap(find.text('Reply'));
    await tester.enterText(find.byType(TextField), 'Worth the rewatch.');
    tester.view.viewInsets = const FakeViewPadding(bottom: 340);
    await capture('keyboard-chat');
    tester.view.resetViewInsets();
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await tester.tap(find.byTooltip('Reactions'));
    await capture('sticker-studio');
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    final enter = find.byTooltip('Fullscreen');
    final surface = find.byType(RoomVideoSurface);
    if (enter.hitTestable().evaluate().isEmpty) {
      await tester.tapAt(tester.getCenter(surface));
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(enter.hitTestable(), findsOneWidget);
    await tester.tap(enter.hitTestable());
    tester.view.physicalSize = const Size(844, 390);
    await tester.pump();
    expect(find.byTooltip('Exit fullscreen').hitTestable(), findsOneWidget);
    expect(tester.getSize(surface), const Size(844, 390));
    expect(tester.widget<RoomVideoSurface>(surface).fit, BoxFit.contain);
    await capture('fullscreen');
  });
}
