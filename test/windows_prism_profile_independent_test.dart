import 'support/windows_prism_fonts.dart';

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchto/app.dart';
import 'package:watchto/screens/profile_screen.dart';
import 'package:watchto/soul_night/appearance.dart';
import 'package:watchto/soul_night/prism_settings.dart';
import 'package:watchto/state/app_state.dart';
import 'package:watchto/widgets/inputs.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadWindowsPrismFonts);
  Future<AppState> boot(WidgetTester tester, {double width = 390}) async {
    SharedPreferences.setMockInitialValues({
      'displayName': 'Independent repair check',
      AppearanceController.preferenceKey: jsonEncode({
        'experience': 'prismGlass',
        'brightness': 'dark',
        'motion': 'reduced',
        'intensity': .3,
        'disabled': ['winter'],
        'prismMotion': 'reduced',
        'prismReadability': true,
      }),
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 1000);
    tester.view.padding = const FakeViewPadding(
      left: 20,
      top: 44,
      right: 24,
      bottom: 34,
    );
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(const WatchtoApp());
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    return tester.widget<AppScope>(find.byType(AppScope)).notifier!;
  }

  Finder profileScrollable() => find.descendant(
    of: find.byType(ProfileScreen),
    matching: find.byType(Scrollable),
  );

  Future<void> revealProfile(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
  }

  Future<double?> openProfile(WidgetTester tester, bool fromStyle) async {
    double? originOffset;
    if (fromStyle) {
      await tester.tap(find.text('Style'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Profile & preferences'),
        250,
        scrollable: find.byType(Scrollable).last,
      );
      originOffset = tester
          .state<ScrollableState>(find.byType(Scrollable).last)
          .position
          .pixels;
      await tester.tap(find.text('Profile & preferences'));
    } else {
      await tester.tap(find.byTooltip('Profile & preferences'));
    }
    await tester.pumpAndSettle();
    expect(find.byType(ProfileScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
    return originOffset;
  }

  for (final width in [320.0, 768.0, 1024.0]) {
    for (final fromStyle in [false, true]) {
      windowsPrismTestWidgets(
        'independent profile resize lifecycle system return $width style=$fromStyle',
        (tester) async {
          await boot(tester, width: width);
          final originOffset = await openProfile(tester, fromStyle);
          final back = find.byType(BackButton);
          expect(tester.getSize(back).shortestSide, greaterThanOrEqualTo(48));
          expect(tester.getRect(back).left, greaterThanOrEqualTo(20));
          expect(tester.getRect(back).top, greaterThanOrEqualTo(44));
          expect(find.byType(BackdropFilter), findsNothing);
          await revealProfile(
            tester,
            find.text('Watchto · v0.1 · design preview'),
          );
          expect(back.hitTestable(), findsOneWidget);
          tester.view.physicalSize = const Size(768, 500);
          tester.view.viewInsets = const FakeViewPadding(bottom: 180);
          tester.view.padding = const FakeViewPadding(
            left: 20,
            top: 44,
            right: 24,
          );
          await tester.pumpAndSettle();
          expect(
            tester.getRect(profileScrollable()).bottom,
            lessThanOrEqualTo(320),
          );
          expect(back.hitTestable(), findsOneWidget);
          for (final lifecycle in [
            AppLifecycleState.inactive,
            AppLifecycleState.hidden,
            AppLifecycleState.paused,
          ]) {
            tester.binding.handleAppLifecycleStateChanged(lifecycle);
          }
          await tester.pump();
          expect(tester.hasRunningAnimations, isFalse);
          for (final lifecycle in [
            AppLifecycleState.hidden,
            AppLifecycleState.inactive,
            AppLifecycleState.resumed,
          ]) {
            tester.binding.handleAppLifecycleStateChanged(lifecycle);
          }
          await tester.pumpAndSettle();
          tester.view.viewInsets = const FakeViewPadding();
          tester.view.padding = const FakeViewPadding(
            left: 20,
            top: 44,
            right: 24,
            bottom: 34,
          );
          tester.view.physicalSize = Size(width, 1000);
          await tester.pumpAndSettle();
          expect(await tester.binding.handlePopRoute(), isTrue);
          await tester.pumpAndSettle();
          expect(find.byType(ProfileScreen), findsNothing);
          if (fromStyle) {
            expect(find.byType(PrismSettings), findsOneWidget);
            expect(
              tester
                  .state<ScrollableState>(find.byType(Scrollable).last)
                  .position
                  .pixels,
              closeTo(originOffset!, 1),
            );
          } else {
            expect(find.text('GOOD'), findsOneWidget);
          }
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(seconds: 1));
          expect(tester.binding.transientCallbackCount, 0);
        },
      );
    }
  }

  windowsPrismTestWidgets(
    'independent profile edit dialog saves plain text and restores',
    (tester) async {
      final state = await boot(tester);
      await openProfile(tester, false);
      await revealProfile(tester, find.text('Edit profile'));
      await tester.tap(find.text('Edit profile'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      const name = '<b>Prism guest</b>';
      await tester.enterText(find.byType(TextFormField), name);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(state.user!.name, name);
      expect(find.text(name), findsOneWidget);
      final preferences = await SharedPreferences.getInstance();
      expect(preferences.getString('displayName'), name);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await openProfile(tester, false);
      await revealProfile(tester, find.text('Edit profile'));
      await tester.tap(find.text('Edit profile'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'Discard me');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(ProfileScreen), findsOneWidget);
      expect(state.user!.name, name);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(const WatchtoApp());
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      final restored = tester.widget<AppScope>(find.byType(AppScope)).notifier!;
      expect(restored.user!.name, name);
      expect(restored.appearance.prism, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  for (final fromStyle in [false, true]) {
    windowsPrismTestWidgets(
      'independent profile real nested theme cycle style=$fromStyle',
      (tester) async {
        final state = await boot(tester, width: 1024);
        await openProfile(tester, fromStyle);
        await revealProfile(tester, find.text('Themes'));
        await tester.tap(find.text('Themes'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Classic').last);
        await tester.pumpAndSettle();
        expect(state.appearance.experience, UiExperience.classic);
        expect(state.appearance.brightness, ThemeMode.dark);
        await tester.tap(find.text('Soul Night').last);
        await tester.pumpAndSettle();
        expect(state.appearance.experience, UiExperience.soulNight);
        expect(state.appearance.motion, SoulMotion.reduced);
        expect(state.appearance.intensity, .3);
        expect(state.appearance.enabled(SoulFeature.winter), isFalse);
        await tester.tap(find.text('Prism Glass').last);
        await tester.pumpAndSettle();
        expect(state.appearance.prism, isTrue);
        expect(state.appearance.prismReadability, isTrue);
        expect(state.appearance.prismMotion, SoulMotion.reduced);
        expect(await tester.binding.handlePopRoute(), isTrue);
        await tester.pumpAndSettle();
        expect(find.byType(ProfileScreen), findsOneWidget);
        expect(await tester.binding.handlePopRoute(), isTrue);
        await tester.pumpAndSettle();
        expect(find.byType(ProfileScreen), findsNothing);
        expect(
          fromStyle ? find.byType(PrismSettings) : find.text('GOOD'),
          findsOneWidget,
        );
        final preferences = await SharedPreferences.getInstance();
        final restored = AppearanceController()..restore(preferences);
        addTearDown(restored.dispose);
        expect(restored.prism, isTrue);
        expect(restored.motion, SoulMotion.reduced);
        expect(restored.intensity, .3);
        expect(restored.enabled(SoulFeature.winter), isFalse);
        expect(restored.brightness, ThemeMode.dark);
        expect(tester.takeException(), isNull);
      },
    );
  }

  windowsPrismTestWidgets(
    'independent existing quality action persists through profile route',
    (tester) async {
      final state = await boot(tester);
      await openProfile(tester, true);
      final quality = find.byType(WtSegmented<String>);
      await revealProfile(tester, quality);
      final option = find.descendant(of: quality, matching: find.text('720p'));
      await tester.ensureVisible(option);
      await tester.tap(option);
      await tester.pumpAndSettle();
      expect(state.defaultQuality, '720p');
      final preferences = await SharedPreferences.getInstance();
      expect(preferences.getString('defaultQuality'), '720p');
      await tester.pageBack();
      await tester.pumpAndSettle();
      await openProfile(tester, true);
      expect(tester.widget<WtSegmented<String>>(quality).value, '720p');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(const WatchtoApp());
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(
        tester.widget<AppScope>(find.byType(AppScope)).notifier!.defaultQuality,
        '720p',
      );
      expect(tester.takeException(), isNull);
    },
  );
}
