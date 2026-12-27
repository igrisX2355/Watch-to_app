import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watchto/models/models.dart';
import 'package:watchto/screens/app_shell.dart';
import 'package:watchto/screens/create_room_screen.dart';
import 'package:watchto/screens/join_room_screen.dart';
import 'package:watchto/screens/room_screen.dart';
import 'package:watchto/screens/welcome_screen.dart';
import 'package:watchto/services/mock_service.dart';
import 'package:watchto/state/app_state.dart';
import 'package:watchto/theme/app_theme.dart';
import 'package:watchto/widgets/room_settings_sheet.dart';
import 'package:watchto/widgets/room_video_surface.dart';
import 'package:watchto/widgets/share_stage.dart';

void main() {
  const enabled = bool.fromEnvironment('WATCHTO_RENDER_ROOM');
  testWidgets('render room review frames', skip: !enabled, (tester) async {
    for (final family in [
      'Roboto-Regular',
      'NotoColorEmoji',
      'NotoSansDevanagari-VF',
      'NotoNaskhArabic-Regular',
    ]) {
      final font = File('/system/fonts/$family.ttf');
      if (!font.existsSync()) continue;
      await (FontLoader(family.split('-').first)..addFont(
            Future.value(ByteData.sublistView(font.readAsBytesSync())),
          ))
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
    Future<void> render({
      bool light = false,
      bool reduced = false,
      double scale = 1,
      Widget? home,
    }) {
      final theme = light ? AppTheme.light() : AppTheme.dark();
      return tester.pumpWidget(
        RepaintBoundary(
          key: frame,
          child: AppScope(
            state: state,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              themeAnimationDuration: Duration.zero,
              theme: theme.copyWith(
                textTheme: theme.textTheme.apply(
                  fontFamilyFallback: const [
                    'NotoColorEmoji',
                    'NotoSansDevanagari',
                    'NotoNaskhArabic',
                  ],
                ),
              ),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  disableAnimations: reduced,
                  textScaler: TextScaler.linear(scale),
                ),
                child: child!,
              ),
              home: home ?? const RoomScreen(),
            ),
          ),
        ),
      );
    }

    Future<void> capture(String name) async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byKey(frame),
        matchesGoldenFile('${Directory.systemTemp.path}/watchto-$name.png'),
      );
    }

    Future<void> closeSheet() async {
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
    }

    await render();
    await capture('portrait-chat');
    await tester.longPress(find.text('That opening shot!'));
    await capture('actions');
    await tester.tap(find.text('Reply'));
    await capture('reply');
    await tester.enterText(find.byType(TextField), 'Worth the rewatch.');
    tester.view.viewInsets = const FakeViewPadding(bottom: 340);
    await capture('keyboard-chat');
    tester.view.resetViewInsets();
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await tester.tap(find.byTooltip('Reactions'));
    await capture('sticker-studio');
    for (final pack in ['Cinema', 'Desi', 'Afterglow', 'Chaos']) {
      await tester.ensureVisible(find.text(pack));
      await tester.pump();
      await tester.tap(find.text(pack));
      await capture(pack.toLowerCase());
    }
    await closeSheet();
    await tester.tap(find.byTooltip('Send'));
    messages.last.reactions.addAll({
      '💜': {state.self!.id, 'sam'},
      '😂': {'chris'},
      '🔥': {for (var index = 0; index < 1234; index++) '$index'},
      '🍿': {'aarav'},
    });
    await capture('reactions');
    for (final tab in ['People', 'Voice', 'Chat']) {
      await tester.tap(find.text(tab));
      await capture(tab.toLowerCase());
    }
    await tester.tap(find.byTooltip('Player settings'));
    await capture('player-settings');
    await closeSheet();
    final room = state.activeRoom!;
    room.hostId = state.self!.id;
    showRoomSettings(tester.element(find.byType(RoomScreen)), room);
    await capture('room-settings');
    await closeSheet();
    for (final video in MockService().trending().take(3)) {
      state.enqueueVideo(video);
    }
    await tester.pump();
    await tester.tap(find.byIcon(Icons.queue_music_rounded));
    await capture('queue');
    await closeSheet();
    await tester.tap(find.byTooltip('Search & play in this room'));
    await capture('search');
    await closeSheet();
    tester.view.physicalSize = const Size(1440, 900);
    await capture('desktop');
    state.togglePeople();
    await capture('dual');
    tester.view.physicalSize = const Size(844, 390);
    await capture('split');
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
    await tester.tap(find.byTooltip('Exit fullscreen').hitTestable());
    await tester.pump();
    tester.view.physicalSize = const Size(320, 568);
    messages.clear();
    stamped = 0;
    state.setConnection(ConnectionStatus.reconnecting);
    await render(light: true, scale: 1.55, reduced: true);
    await capture('empty');
    state.setConnection(ConnectionStatus.connected);
    state.sendMessage('क्या सीन है! • What a scene!');
    await capture('large');
    tester.view.physicalSize = const Size(390, 844);
    await render(light: true, reduced: true);
    await capture('light');
    await tester.longPress(find.text('क्या सीन है! • What a scene!'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    await tester.tap(find.text('Reply'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Cancel reply'), findsOneWidget);
    tester.view.physicalSize = const Size(320, 568);
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await render(light: true, scale: 1.55, reduced: true);
    await capture('compact-reply');
    expect(find.byTooltip('Cancel reply').hitTestable(), findsOneWidget);
    tester.view.resetViewInsets();
    tester.view.physicalSize = const Size(390, 844);
    room.sharing = 'paused';
    await render(
      home: Scaffold(
        body: ShareStage(
          room: room,
          fullscreen: false,
          toggleFullscreen: () {},
        ),
      ),
    );
    await capture('sharing');
    await tester.pump(const Duration(seconds: 2));
    await render(home: const WelcomeScreen());
    await capture('welcome');
    await render(home: const JoinRoomScreen());
    await capture('join');
    await render(home: CreateRoomScreen(initialVideo: room.video));
    await capture('create');
    await render(home: const AppShell());
    await tester.pump(const Duration(seconds: 1));
    await capture('discover');
    for (final page in ['Rooms', 'Profile']) {
      await tester.tap(find.text(page).hitTestable().last);
      await capture(page.toLowerCase());
    }
    tester.view.physicalSize = const Size(1440, 900);
    await render(home: const AppShell(), light: true);
    await capture('desktop-profile');
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
