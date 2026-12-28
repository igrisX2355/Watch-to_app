import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchto/app.dart';
import 'package:watchto/models/models.dart';
import 'package:watchto/screens/room_screen.dart';
import 'package:watchto/services/framework_client.dart';
import 'package:watchto/services/mock_service.dart';
import 'package:watchto/soul_night/appearance.dart';
import 'package:watchto/soul_night/celebrations.dart';
import 'package:watchto/soul_night/sky.dart';
import 'package:watchto/soul_night/souls.dart';
import 'package:watchto/state/app_state.dart';
import 'package:watchto/theme/app_theme.dart';
import 'package:watchto/widgets/room_video_surface.dart';
import 'package:watchto/widgets/share_stage.dart';

class _InviteClient extends FrameworkClient {
  _InviteClient() : super(baseUrl: 'https://fixture.invalid');

  @override
  Future<List<ServerChat>> chatHistory(String roomId) async => [];

  @override
  Stream<Map<String, dynamic>> watchRoom(String roomId) => const Stream.empty();
}

void main() {
  const capture = bool.fromEnvironment('WATCHTO_RENDER_SOUL');
  const frame = ValueKey('soul-review');
  final pip = find.byKey(const ValueKey('pip-flight'));
  var fontsLoaded = false;

  Future<void> shot(WidgetTester tester, String name) async {
    if (!capture) return;
    await expectLater(
      find.byKey(frame),
      matchesGoldenFile('${Directory.systemTemp.path}/soul-$name.png'),
    );
  }

  Future<void> setup(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    if (capture && !fontsLoaded) {
      fontsLoaded = true;
      for (final family in ['Roboto-Regular', 'NotoColorEmoji']) {
        final file = File('/system/fonts/$family.ttf');
        if (file.existsSync()) {
          await (FontLoader(family.split('-').first)..addFont(
                Future.value(ByteData.sublistView(file.readAsBytesSync())),
              ))
              .load();
        }
      }
    }
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 520));
    await tester.pump();
    expect(tester.takeException(), isNull);
  }

  Future<AppState> room(
    WidgetTester tester, {
    bool reduced = false,
    FrameworkClient? client,
  }) async {
    await setup(tester);
    final state = AppState(client: client)
      ..setDisplayName('Meera', avatar: 'orbit2');
    addTearDown(state.dispose);
    final featured = MockService().featuredRoom()..playing = false;
    state.openRoom(
      client == null
          ? featured
          : Room(
              id: featured.id,
              name: featured.name,
              code: '1a2b3c4d5e6f7890',
              hostId: featured.hostId,
              video: featured.video,
              participants: featured.participants,
            ),
    );
    await tester.pumpWidget(
      RepaintBoundary(
        key: frame,
        child: AppScope(
          state: state,
          child: AppearanceScope(
            appearance: state.appearance,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: AppTheme.soulNight(),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(disableAnimations: reduced),
                child: child!,
              ),
              home: const RoomScreen(),
            ),
          ),
        ),
      ),
    );
    await settle(tester);
    return state;
  }

  test('six choices never expose either companion', () {
    expect(Soul.avatars.length, 6);
    for (final (index, soul) in Soul.avatars.indexed) {
      expect(Soul.fromSeed('orbit$index', ''), soul);
    }
    for (final seed in ['', 'orbit6', 'orbit7', 'momo', 'pip', 'orbit1234']) {
      expect(Soul.avatars, contains(Soul.fromSeed(seed, 'Meera')));
    }
    expect(choreography('hello 💜'), isNull);
    expect(choreography('💜'), Dance.heart);
  });

  testWidgets('welcome and profile switch experiences and remember settings', (
    tester,
  ) async {
    await setup(tester);
    await tester.pumpWidget(
      const RepaintBoundary(key: frame, child: WatchtoApp()),
    );
    await settle(tester);
    expect(find.byType(NightSky), findsOneWidget);
    await tester.tap(find.text('Themes'));
    await settle(tester);
    await shot(tester, 'themes');
    await tester.tap(find.text('Soul animations'));
    await tester.tap(find.text('Winter magic'));
    await settle(tester);
    final restored = AppearanceController()
      ..restore(await SharedPreferences.getInstance());
    expect(restored.night, isTrue);
    expect(restored.enabled(SoulFeature.animations), isFalse);
    expect(restored.enabled(SoulFeature.winter), isFalse);
    await tester.binding.handlePopRoute();
    await settle(tester);
    await shot(tester, 'welcome');
    await tester.enterText(find.byType(TextField), 'Meera');
    await tester.ensureVisible(find.text('Start watching'));
    await tester.tap(find.text('Start watching'));
    await settle(tester);
    await settle(tester);
    await shot(tester, 'lobby');
    await tester.tap(find.text('Profile'));
    await settle(tester);
    await shot(tester, 'profile');
    await tester.ensureVisible(find.text('Themes'));
    await tester.tap(find.text('Themes'));
    await settle(tester);
    await tester.tap(find.text('Classic'));
    await settle(tester);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.text('Profile & preferences'), findsOneWidget);
    expect(find.byType(NightSky), findsNothing);
    restored.restore(await SharedPreferences.getInstance());
    expect(restored.night, isFalse);
    restored.dispose();
  });

  for (final remote in [false, true]) {
    testWidgets(
      '${remote ? 'Remote' : 'Local'} invitations copy the full room code',
      (tester) async {
        final state = await room(
          tester,
          client: remote ? _InviteClient() : null,
        );
        final code = state.activeRoom!.code.toUpperCase();
        if (remote) {
          expect(state.inviteCodeFor(MockService().featuredRoom()), isNull);
        }
        final copied = <String>[];
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              copied.add(call.arguments['text'] as String);
            }
            return null;
          },
        );
        await tester.tap(find.byTooltip('Invite'));
        if (remote) {
          await settle(tester);
          await tester.tap(find.text('Copy room code'));
        }
        await settle(tester);
        expect(copied, [code]);
        if (remote) {
          await tester.tap(find.byTooltip('Invite'));
          await settle(tester);
          await tester.tap(find.text('Copy room link'));
          await settle(tester);
          expect(copied, [code, 'https://watchto.app/r/$code']);
        } else {
          await tester.tap(find.byTooltip('More'));
          await settle(tester);
          await tester.tap(find.text('Room settings'));
          await settle(tester);
          await tester.tap(find.byTooltip('Copy code'));
          await settle(tester);
          expect(copied, [code, code]);
        }
        await tester.pump(const Duration(seconds: 3));
      },
    );
  }

  testWidgets('celebrations stay in chat while fullscreen allows barrage', (
    tester,
  ) async {
    final state = await room(tester);
    final surface = find.byType(RoomVideoSurface);
    final original = tester.state(surface);
    await shot(tester, 'chat');
    state.sendMessage('great 🎉');
    await tester.pump();
    expect(pip, findsNothing);
    state.sendMessage('🎉');
    await settle(tester);
    expect(pip, findsOneWidget);
    expect(tester.getRect(pip).overlaps(tester.getRect(surface)), isFalse);
    for (var index = 0; index < 5; index++) {
      state.sendMessage('🔥');
    }
    await tester.pump(const Duration(milliseconds: 300));
    expect(pip, findsOneWidget);
    await shot(tester, 'pip');
    await tester.tap(find.byTooltip('Fullscreen'));
    await tester.pump();
    expect(pip, findsNothing);
    expect(find.byType(NightSky), findsNothing);
    expect(find.byType(Momo), findsNothing);
    expect(find.byTooltip('Hide flying chat'), findsOneWidget);
    state.sendMessage('💜');
    await settle(tester);
    await shot(tester, 'fullscreen');
    await tester.tap(find.byTooltip('Exit fullscreen'));
    await settle(tester);
    expect(tester.state(surface), same(original));
    expect(pip, findsNothing);
    await tester.pump(const Duration(seconds: 2));
    expect(pip, findsNothing);
  });

  testWidgets('Soul Night barrage handles full history and confirmations', (
    tester,
  ) async {
    final state = await room(tester, reduced: true);
    final messages = state.activeRoom!.messages;
    ChatMessage message(String id, String text) => ChatMessage(
      id: id,
      authorId: 'peer',
      authorName: 'Peer',
      avatarSeed: 'orbit2',
      text: text,
      time: DateTime(2026),
      showBarrage: true,
    );
    messages
      ..clear()
      ..addAll(
        List.generate(130, (index) => message('old-$index', 'Old $index')),
      );
    await tester.tap(find.byTooltip('Fullscreen'));
    await tester.pump();
    expect(find.text('Peer  ·  Old 129'), findsNothing);
    messages
      ..removeAt(0)
      ..add(message('pending-fresh', 'New message 🎉'));
    state.notifyListeners();
    await tester.pump();
    expect(find.text('Peer  ·  New message 🎉'), findsOneWidget);
    messages.last = message('fresh', 'New message 🎉');
    state.notifyListeners();
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('Peer  ·  New message 🎉'), findsNothing);
    messages.add(message('pending-failed', 'Failed message'));
    state.notifyListeners();
    await tester.pump();
    expect(find.text('Peer  ·  Failed message'), findsOneWidget);
    messages.last = message('peer', 'Incoming message');
    state.notifyListeners();
    await tester.pump();
    expect(find.text('Peer  ·  Failed message'), findsNothing);
    expect(find.text('Peer  ·  Incoming message'), findsOneWidget);
    await tester.tap(find.byTooltip('Hide flying chat'));
    await tester.pump();
    expect(find.text('Peer  ·  Incoming message'), findsNothing);
    await tester.tap(find.byTooltip('Exit fullscreen'));
    await tester.pump();
    await tester.tap(find.byTooltip('Fullscreen'));
    await tester.pump();
    expect(find.byTooltip('Show flying chat'), findsOneWidget);
  });

  testWidgets(
    'master toggle immediately stops Pip and Momo without disabling sky',
    (tester) async {
      final state = await room(tester);
      state.sendMessage('😍');
      await settle(tester);
      expect(pip, findsOneWidget);
      state.appearance.update(toggle: SoulFeature.animations);
      await tester.pump();
      expect(pip, findsNothing);
      expect(find.byType(NightSky), findsOneWidget);
      for (final paint in tester.widgetList<CustomPaint>(
        find.byType(CustomPaint),
      )) {
        if (paint.painter case final SoulPainter painter) {
          expect(painter.clock, isNull);
        }
      }
      await tester.pump(const Duration(seconds: 3));
      state.sendMessage('🔥');
      await settle(tester);
      expect(pip, findsNothing);
      await tester.pump(const Duration(seconds: 2));
    },
  );

  testWidgets('reduced motion and reaction toggle never launch Pip', (
    tester,
  ) async {
    final state = await room(tester, reduced: true);
    state.sendMessage('🔥');
    await tester.pump();
    expect(pip, findsNothing);
    expect(find.byKey(const ValueKey('soul-highlight')), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    state.appearance.update(toggle: SoulFeature.reactions);
    await tester.pump();
    state.sendMessage('🔥');
    await tester.pump();
    expect(find.byKey(const ValueKey('soul-highlight')), findsNothing);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets(
    'social dock keeps draft and playback through resize and switching',
    (tester) async {
      final state = await room(tester);
      final surface = find.byType(RoomVideoSurface);
      final original = tester.state(surface);
      await tester.enterText(find.byType(TextField), 'Still here');
      tester.view.viewInsets = const FakeViewPadding(bottom: 320);
      await settle(tester);
      expect(find.byTooltip('Send').hitTestable(), findsOneWidget);
      tester.view.resetViewInsets();
      for (final size in [
        const Size(320, 568),
        const Size(844, 390),
        const Size(1024, 660),
        const Size(1440, 900),
      ]) {
        tester.view.physicalSize = size;
        await settle(tester);
        expect(tester.state(surface), same(original));
        await shot(tester, 'room-${size.width.toInt()}');
        for (final tab in ['Voice', 'People', 'Queue', 'Chat']) {
          await tester.tap(find.text(tab).first);
          await settle(tester);
        }
      }
      state.appearance.update(experience: UiExperience.classic);
      await settle(tester);
      expect(tester.state(surface), same(original));
      state.appearance.update(experience: UiExperience.soulNight);
      await settle(tester);
      await tester.tap(find.byTooltip('Send'));
      await tester.pump();
      expect(state.activeRoom!.messages.last.text, 'Still here');
      await tester.pump(const Duration(seconds: 2));
    },
  );

  testWidgets('screen sharing drops floating reactions while fullscreen', (
    tester,
  ) async {
    final state = await room(tester);
    final active = state.activeRoom!;
    Future<void> share(bool fullscreen) => tester.pumpWidget(
      AppScope(
        state: state,
        child: AppearanceScope(
          appearance: state.appearance,
          child: MaterialApp(
            home: Scaffold(
              body: ShareStage(
                room: active,
                fullscreen: fullscreen,
                toggleFullscreen: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await share(false);
    state.floating.add('🎉');
    await settle(tester);
    expect(find.text('🎉'), findsOneWidget);
    await share(true);
    state.floating.add('🔥');
    await settle(tester);
    await share(false);
    expect(find.text('🎉'), findsNothing);
    expect(find.text('🔥'), findsNothing);
  });
}
