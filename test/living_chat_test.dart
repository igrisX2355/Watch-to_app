import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchto/models/models.dart';
import 'package:watchto/services/mock_service.dart';
import 'package:watchto/soul_night/appearance.dart';
import 'package:watchto/soul_night/living_chat.dart';
import 'package:watchto/soul_night/living_motion.dart';
import 'package:watchto/soul_night/living_stage.dart';
import 'package:watchto/soul_night/prism_cinema.dart';
import 'package:watchto/soul_night/prism_presence.dart';
import 'package:watchto/soul_night/prism_widgets.dart';
import 'package:watchto/state/app_state.dart';
import 'package:watchto/theme/app_theme.dart';
import 'package:watchto/widgets/chat_panel.dart';
import 'package:watchto/widgets/room_settings_sheet.dart';
import 'package:watchto/widgets/voice_panel.dart';

Future<AppState> _mount(
  WidgetTester tester, {
  UiExperience experience = UiExperience.prismGlass,
}) async {
  SharedPreferences.setMockInitialValues({});
  final state = AppState()..setDisplayName('Mira');
  final room = MockService().featuredRoom()..playing = false;
  room.hostId = 'you';
  room.participants.first.role = Role.member;
  room.messages.clear();
  for (var index = 0; index < 30; index++) {
    room.messages.add(
      ChatMessage(
        id: 'chat-$index',
        authorId: 'guest',
        authorName: 'Guest',
        avatarSeed: 'ice',
        text: 'Message $index',
        time: DateTime(2026, 12, 30, 10, index),
      ),
    );
  }
  state.openRoom(room);
  state.appearance.update(experience: experience, prismMotion: SoulMotion.full);
  final draft = ChatDraft();
  var tab = 0;
  var theatre = false;
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1152, 842);
  addTearDown(tester.view.reset);
  addTearDown(state.dispose);
  addTearDown(draft.dispose);
  await tester.pumpWidget(
    AppScope(
      state: state,
      child: AppearanceScope(
        appearance: state.appearance,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: PrismScene(
              living: true,
              child: StatefulBuilder(
                builder: (context, update) => PrismCinema(
                  room: room,
                  player: const SizedBox.expand(key: ValueKey('player')),
                  more: const SizedBox.shrink(),
                  invite: () {},
                  theatre: theatre,
                  toggleTheatre: () => update(() => theatre = !theatre),
                  draft: draft,
                  tab: tab,
                  select: (next) => update(() => tab = next),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return state;
}

Future<void> _tab(WidgetTester tester, String name) async {
  final button = find.descendant(
    of: find.byType(PrismAction),
    matching: find.text(name),
  );
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 24));
}

CustomPainter _overlay(WidgetTester tester, String name) => tester
    .widgetList<CustomPaint>(find.byType(CustomPaint))
    .map((widget) => widget.foregroundPainter)
    .whereType<CustomPainter>()
    .firstWhere((painter) => painter.runtimeType.toString() == name);

class _BurstCanvas implements Canvas {
  int paths = 0, batches = 0, sprites = 0;
  ui.Image? texture;

  @override
  dynamic noSuchMethod(Invocation call) {
    if (call.memberName == #drawPath) paths++;
    if (call.memberName == #drawRawAtlas) {
      batches++;
      texture = call.positionalArguments.first as ui.Image;
      sprites += (call.positionalArguments[1] as Float32List).length ~/ 4;
    }
    return null;
  }
}

void main() {
  testWidgets('overlapping reactions keep all sparks with bounded draw calls', (
    tester,
  ) async {
    final state = await _mount(tester);
    final clock = LivingStage.of(tester.element(find.byType(ChatPanel)))!;
    clock.governor.configure(LivingTier.ultra);
    for (final symbol in ['💜', '😂', '⭐']) {
      await state.toggleReaction(state.activeRoom!.messages.last, symbol);
    }
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 65));
    final painter = _overlay(tester, '_ChatPainter');
    const size = Size(340, 480);
    final probe = _BurstCanvas();
    painter.paint(probe, size);
    debugPrint(
      'BURST paths=${probe.paths} batches=${probe.batches} sprites=${probe.sprites}',
    );
    if (const bool.fromEnvironment('BURST_BENCHMARK')) {
      final samples = <int>[];
      for (var run = 0; run < 9; run++) {
        final watch = Stopwatch()..start();
        for (var frame = 0; frame < 80; frame++) {
          final recorder = ui.PictureRecorder();
          painter.paint(Canvas(recorder), size);
          recorder.endRecording().dispose();
        }
        samples.add(watch.elapsedMicroseconds ~/ 80);
      }
      debugPrint('BURST recording_us=${samples..sort()}');
    }
    expect(probe.paths + probe.sprites, 72);
    expect(probe.paths + probe.batches, lessThanOrEqualTo(6));
    final second = _BurstCanvas();
    painter.paint(second, size);
    expect(second.texture, same(probe.texture));
    await tester.pumpWidget(const SizedBox.shrink());
    expect(probe.texture!.debugDisposed, isTrue);
  });

  test('animation accepts full emoji clusters but not chat text', () {
    for (final symbol in [
      '👩🏽‍❤️‍💋‍👨🏿',
      '⭐',
      '❤️‍🔥',
      '😂',
      '🪷',
      '☕',
      '🇮🇳',
      '1️⃣',
    ]) {
      expect(isLivingReaction(symbol), isTrue, reason: symbol);
    }
    for (final text in ['', 'a', '1', 'hi 🔥', '😂😂']) {
      expect(isLivingReaction(text), isFalse, reason: text);
    }
  });

  testWidgets(
    'Nightscape reactions animate a companion at the chat edge without replacing the player',
    (tester) async {
      final state = await _mount(tester, experience: UiExperience.nightscape);
      final player = tester.element(find.byKey(const ValueKey('player')));
      final room = state.activeRoom!;
      final revision = state.sourceRevision;
      void render(Canvas canvas) =>
          _overlay(tester, '_ChatPainter').paint(canvas, const Size(340, 480));
      expect(render, isNot(paints..arc()));
      await state.toggleReaction(room.messages.last, '⭐');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(render, paints..arc());
      for (var frame = 0; frame < 16; frame++) {
        await tester.pump(const Duration(milliseconds: 70));
      }
      expect(render, isNot(paints..arc()));
      expect(
        tester.element(find.byKey(const ValueKey('player'))),
        same(player),
      );
      expect(state.sourceRevision, revision);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'rapid pack reversal, cancellation and immediate choice preserve draft and route',
    (tester) async {
      final state = await _mount(tester);
      final room = state.activeRoom!;
      final revision = state.sourceRevision;
      final chat = tester.state(find.byType(ChatPanel));
      final clock = LivingStage.of(chat.context)!;
      await tester.enterText(find.byType(TextField), 'still here');
      await tester.tap(find.byTooltip('Reactions'));
      await tester.pumpAndSettle();
      expect(clock.running, isFalse);
      final press = await tester.startGesture(
        tester.getCenter(find.text('LOL')),
      );
      await tester.pump(const Duration(milliseconds: 35));
      await press.cancel();
      for (final (pack, label) in [
        ('Cinema', 'Popcorn'),
        ('Desi', 'Chai break'),
        ('Cinema', 'Popcorn'),
        ('Stickers', 'LOL'),
      ]) {
        await tester.tap(find.text(pack));
        await tester.pump();
        expect(find.text(label), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(PrismSheet),
            matching: find.byType(SnapshotWidget),
          ),
          pack == 'Stickers' ? findsNothing : findsNWidgets(3),
        );
        await tester.pump(const Duration(milliseconds: 18));
      }
      expect(room.messages.length, 30);
      await tester.tap(find.text('LOL'));
      await tester.pumpAndSettle();
      expect(
        (Canvas canvas) => _overlay(
          tester,
          '_ChatPainter',
        ).paint(canvas, const Size(340, 480)),
        paints..path(),
      );
      expect(room.messages.length, 31);
      expect(room.messages.last.text, '😂');
      expect(tester.state(find.byType(ChatPanel)), same(chat));
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'still here',
      );
      expect(clock.running, isTrue);
      expect(state.sourceRevision, revision);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 2));
      expect(clock.running, isFalse);
    },
  );

  testWidgets(
    'paint-only local typing, scroll and reaction effects stop on cover and reduced motion',
    (tester) async {
      final state = await _mount(tester);
      final room = state.activeRoom!;
      final painter = _overlay(tester, '_ChatPainter');
      void render(Canvas canvas) => painter.paint(canvas, const Size(340, 480));
      expect(render, isNot(paints..path()));
      final field = tester.widget<TextField>(find.byType(TextField));
      field.controller!.text = 'composing';
      expect(
        render,
        paints
          ..circle()
          ..circle()
          ..circle(),
      );
      field.controller!.clear();
      await state.toggleReaction(room.messages.last, '💜');
      expect(render, paints..path());
      await tester.pumpAndSettle();
      final scroll = tester
          .widget<ListView>(
            find.descendant(
              of: find.byType(ChatPanel),
              matching: find.byType(ListView),
            ),
          )
          .controller!;
      scroll.jumpTo(90);
      await tester.pump();
      expect(render, paints..line());
      final clock = LivingStage.of(
        tester.element(find.byType(LivingChatAtmosphere)),
      )!;
      final start = clock.seconds;
      final builds = <String>[];
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        if (element.widget is ChatPanel ||
            element.widget is PrismCinema ||
            element.widget is LivingChatAtmosphere) {
          builds.add(element.widget.runtimeType.toString());
        }
      };
      addTearDown(() => debugOnRebuildDirtyWidget = null);
      for (var frame = 0; frame < 5; frame++) {
        await tester.pump(const Duration(milliseconds: 40));
      }
      debugOnRebuildDirtyWidget = null;
      expect(clock.seconds, greaterThan(start));
      expect(builds, isEmpty);
      state.appearance.selectLivingTier(LivingTier.reduced);
      await tester.pumpAndSettle();
      expect(clock.running, isFalse);
      await state.toggleReaction(room.messages.last, '🔥');
      await tester.pump();
      expect(
        (Canvas canvas) => _overlay(
          tester,
          '_ChatPainter',
        ).paint(canvas, const Size(340, 480)),
        paintsNothing,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'live voice uses participant levels, excludes stale states and releases clocks',
    (tester) async {
      final state = await _mount(tester);
      final room = state.activeRoom!;
      final person = room.participants.first
        ..speaking = true
        ..level = .32;
      final clock = LivingStage.of(tester.element(find.byType(ChatPanel)))!;
      await _tab(tester, 'Voice');
      await tester.pumpAndSettle();
      expect(find.text('${person.name} is speaking'), findsOneWidget);
      final presence = tester
          .widgetList<PrismPresence>(find.byType(PrismPresence))
          .first;
      expect(presence.level, .32);
      expect(presence.speaking, isTrue);
      final media = state.media
        ..room = room.id
        ..connected = true;
      addTearDown(() => media.room = null);
      media.updateVoiceLevels({'peer': .6, person.id: .4});
      media.changed();
      await tester.pump();
      var broadcasts = 0;
      state.addListener(() => broadcasts++);
      media.updateVoiceLevels({'peer': .6, person.id: .8});
      media.changed();
      await tester.pump();
      expect(broadcasts, 0);
      expect(
        tester
            .widgetList<PrismPresence>(find.byType(PrismPresence))
            .first
            .level,
        .8,
      );
      expect(media.duckVideo, isTrue);
      for (var tick = 0; tick < 3; tick++) {
        media.updateVoiceLevels({});
        media.changed();
      }
      expect(media.duckVideo, isFalse);
      expect(broadcasts, 1);
      media.room = null;
      await tester.pump();
      expect(
        (Canvas canvas) => _overlay(
          tester,
          '_VoicePainter',
        ).paint(canvas, const Size.square(28)),
        paints..line(),
      );
      for (final status in [
        VoiceState.deafened,
        VoiceState.muted,
        VoiceState.connecting,
      ]) {
        person.voiceState = status;
        expect(livingSpeaker(room, person), isFalse);
      }
      person
        ..voiceState = VoiceState.live
        ..blocked = true;
      state.setConnection(ConnectionStatus.connected);
      await tester.pump();
      expect(find.text('${person.name} is speaking'), findsNothing);
      expect(
        tester
            .widgetList<PrismPresence>(find.byType(PrismPresence))
            .first
            .speaking,
        isFalse,
      );
      final voice = tester.element(find.byType(VoicePanel));
      await _tab(tester, 'Chat');
      expect(TickerMode.valuesOf(voice).enabled, isFalse);
      await _tab(tester, 'Voice');
      await tester.tap(find.byTooltip('Theatre'));
      await tester.pump();
      expect(TickerMode.valuesOf(voice).enabled, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(clock.running, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(clock.running, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(clock.running, isFalse);
      expect(tester.binding.transientCallbackCount, 0);
    },
  );

  testWidgets(
    'reply, keyboard, resize and tab reversals preserve player and chat identity',
    (tester) async {
      final state = await _mount(tester);
      final chat = tester.state(find.byType(ChatPanel));
      final player = tester.element(find.byKey(const ValueKey('player')));
      final field = tester.widget<TextField>(find.byType(TextField));
      await tester.longPress(find.text('Message 29'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reply'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'reply draft');
      for (final name in ['People', 'Voice', 'Chat', 'People', 'Chat']) {
        await _tab(tester, name);
      }
      tester.view.physicalSize = const Size(390, 844);
      tester.view.viewInsets = const FakeViewPadding(bottom: 292);
      await tester.pumpAndSettle();
      expect(
        tester.element(find.byKey(const ValueKey('player'))),
        same(player),
      );
      expect(tester.state(find.byType(ChatPanel)), same(chat));
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller,
        same(field.controller),
      );
      expect(find.text('Replying to Guest'), findsOneWidget);
      expect(
        find.ancestor(
          of: find.byTooltip('Cancel reply'),
          matching: find.byType(LivingControl),
        ),
        findsWidgets,
      );
      await tester.tap(find.byTooltip('Send'));
      await tester.pumpAndSettle();
      expect(state.activeRoom!.messages.last.replyTo?.id, 'chat-29');
      expect(field.controller!.text, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 2));
    },
  );

  testWidgets(
    'moderation and end-room cancellation keep the room and release modal stages',
    (tester) async {
      final state = await _mount(tester);
      final room = state.activeRoom!;
      final participants = room.participants.toList();
      final cinema = tester.element(find.byType(PrismCinema));
      final stage = LivingStage.of(cinema)!;
      await _tab(tester, 'People');
      await tester.pumpAndSettle();
      await tester.tap(find.byType(PopupMenuButton<String>).first);
      await tester.pumpAndSettle();
      final kick = find.text('Kick from room');
      final popup = LivingStage.of(tester.element(kick))!;
      expect(
        LivingStage.of(tester.element(find.text('Make host'))),
        same(popup),
      );
      expect(stage.running, isFalse);
      expect(popup.running, isTrue);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(popup.running, isFalse);
      expect(stage.running, isTrue);
      await tester.tap(find.byType(PopupMenuButton<String>).first);
      await tester.pumpAndSettle();
      final reopened = LivingStage.of(tester.element(kick))!;
      expect(reopened, isNot(same(popup)));
      expect(reopened.running, isTrue);
      await tester.tap(kick);
      await tester.pumpAndSettle();
      expect(reopened.running, isFalse);
      expect(popup.running, isFalse);
      expect(find.text('Kick participant?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(room.participants, orderedEquals(participants));
      showRoomSettings(cinema, room);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('End room'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('End room'));
      await tester.pumpAndSettle();
      expect(find.text('End this party?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(state.activeRoom, same(room));
      expect(stage.running, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
