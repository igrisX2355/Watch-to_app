import 'support/windows_prism_fonts.dart';

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchto/app.dart';
import 'package:watchto/screens/profile_screen.dart';
import 'package:watchto/soul_night/appearance.dart';
import 'package:watchto/soul_night/prism_widgets.dart';
import 'package:watchto/soul_night/prism_settings.dart';
import 'package:watchto/soul_night/v2_tokens.dart';
import 'package:watchto/state/app_state.dart';
import 'package:watchto/widgets/inputs.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadWindowsPrismFonts);
  Future<void> boot(
    WidgetTester tester, {
    required double width,
    required double scale,
    bool animate = false,
  }) async {
    SharedPreferences.setMockInitialValues({
      'displayName': 'Meera',
      AppearanceController.preferenceKey: jsonEncode({
        'experience': 'prismGlass',
        'prismMotion': animate ? 'balanced' : 'reduced',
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
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      const RepaintBoundary(
        key: ValueKey('prism-profile-capture'),
        child: WatchtoApp(),
      ),
    );
    await tester.pump();
    await tester.pump(
      animate ? const Duration(milliseconds: 40) : const Duration(seconds: 2),
    );
    await tester.pump();
    if (!animate) await tester.pumpAndSettle();
  }

  Future<void> openProfile(WidgetTester tester, bool fromStyle) async {
    if (fromStyle) {
      await tester.tap(find.text('Style'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Profile & preferences'),
        300,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.text('Profile & preferences'));
    } else {
      await tester.tap(find.byTooltip('Profile & preferences'));
    }
    await tester.pumpAndSettle();
  }

  for (final fromStyle in [false, true]) {
    for (final width in [390.0, 1440.0]) {
      for (final scale in [1.0, 2.0]) {
        final origin = fromStyle ? 'Style' : 'lobby';
        windowsPrismTestWidgets(
          'Prism $origin profile page $width at $scale text has Material safe insets and return',
          (tester) async {
            await boot(tester, width: width, scale: scale);
            await openProfile(tester, fromStyle);
            expect(tester.takeException(), isNull);
            final profile = find.byType(ProfileScreen);
            expect(profile, findsOneWidget);
            expect(
              find.ancestor(of: profile, matching: find.byType(Scaffold)),
              findsOneWidget,
            );
            expect(
              find.ancestor(of: profile, matching: find.byType(Material)),
              findsWidgets,
            );
            expect(
              find.ancestor(of: profile, matching: find.byType(SafeArea)),
              findsOneWidget,
            );
            expect(
              find.ancestor(of: profile, matching: find.byType(PrismScene)),
              findsOneWidget,
            );
            expect(
              tester
                  .widget<Scaffold>(
                    find.ancestor(of: profile, matching: find.byType(Scaffold)),
                  )
                  .backgroundColor,
              PrismTokens.solidGlass,
            );
            expect(find.byType(WtSwitch), findsNWidgets(3));
            expect(find.byType(BackdropFilter), findsNothing);
            expect(tester.hasRunningAnimations, isFalse);
            final back = find.byTooltip('Back');
            expect(back, findsOneWidget);
            final backRect = tester.getRect(back);
            expect(backRect.left, greaterThanOrEqualTo(20));
            expect(backRect.top, greaterThanOrEqualTo(44));
            expect(backRect.right, lessThanOrEqualTo(width - 24));
            expect(backRect.height, greaterThanOrEqualTo(48));
            expect(backRect.width, greaterThanOrEqualTo(48));
            await tester.scrollUntilVisible(
              find.text('Watchto · v0.1 · design preview'),
              300,
              scrollable: find.descendant(
                of: profile,
                matching: find.byType(Scrollable),
              ),
            );
            expect(tester.takeException(), isNull);
            await tester.tap(back);
            await tester.pumpAndSettle();
            expect(profile, findsNothing);
            if (fromStyle) {
              expect(find.byType(PrismSettings), findsOneWidget);
              expect(
                find.text('Profile & preferences').hitTestable(),
                findsOneWidget,
              );
            } else {
              expect(find.text('GOOD'), findsOneWidget);
            }
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  }

  windowsPrismTestWidgets(
    'Prism profile keeps existing preference actions and persistence',
    (tester) async {
      await boot(tester, width: 390, scale: 2);
      await openProfile(tester, true);
      expect(tester.takeException(), isNull);
      final state = tester.widget<AppScope>(find.byType(AppScope)).notifier!;
      final initialFullscreen = state.forceFullscreen;
      final fullscreen = find.byType(WtSwitch).first;
      await tester.ensureVisible(fullscreen);
      await tester.pumpAndSettle();
      await tester.tap(fullscreen);
      await tester.pumpAndSettle();
      expect(state.forceFullscreen, !initialFullscreen);
      final preferences = await SharedPreferences.getInstance();
      expect(preferences.getBool('forceFullscreen'), !initialFullscreen);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await openProfile(tester, true);
      expect(
        tester.widget<WtSwitch>(find.byType(WtSwitch).first).value,
        !initialFullscreen,
      );
      expect(tester.takeException(), isNull);
    },
  );

  windowsPrismTestWidgets(
    'Prism profile return supports keyboard with visible IME',
    (tester) async {
      await boot(tester, width: 390, scale: 2);
      await openProfile(tester, false);
      expect(tester.takeException(), isNull);
      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      tester.view.padding = const FakeViewPadding(left: 20, top: 44, right: 24);
      await tester.pumpAndSettle();
      final profile = find.byType(ProfileScreen);
      final scrollable = find.descendant(
        of: profile,
        matching: find.byType(Scrollable),
      );
      expect(tester.getRect(scrollable).bottom, lessThanOrEqualTo(720));
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      final backIcon = find.descendant(
        of: find.byType(BackButton),
        matching: find.byType(Icon),
      );
      expect(Focus.of(tester.element(backIcon)).hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(profile, findsNothing);
      expect(find.text('GOOD'), findsOneWidget);
      expect(tester.takeException(), isNull);
      final state = tester.widget<AppScope>(find.byType(AppScope)).notifier!;
      expect(state.appearance.prism, isTrue);
    },
  );

  windowsPrismTestWidgets(
    'covering Prism lobby with profile resolves reveal and disposes cleanly',
    (tester) async {
      await boot(tester, width: 390, scale: 1, animate: true);
      expect(tester.hasRunningAnimations, isTrue);
      final reveal = find.byType(PrismReveal, skipOffstage: false);
      final revealElement = tester.element(reveal);
      await tester.tap(find.byTooltip('Profile & preferences'));
      await tester.pump();
      expect(ModalRoute.of(revealElement)!.isCurrent, isFalse);
      final transform = find
          .descendant(
            of: reveal,
            matching: find.byType(Transform, skipOffstage: false),
          )
          .first;
      expect(
        tester.widget<Transform>(transform).transform.getTranslation().y,
        0,
      );
      await tester.pumpAndSettle();
      expect(tester.hasRunningAnimations, isFalse);
      expect(find.byType(BackdropFilter), findsNothing);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
      expect(tester.binding.transientCallbackCount, 0);
      expect(tester.takeException(), isNull);
    },
  );

  windowsPrismTestWidgets('optional local rendered Prism profile inspection', (
    tester,
  ) async {
    final font = File('/system/fonts/Roboto-Regular.ttf');
    if (font.existsSync()) {
      await (FontLoader('Roboto')..addFont(
            Future.value(ByteData.sublistView(font.readAsBytesSync())),
          ))
          .load();
    }
    for (final width in [390.0, 1440.0]) {
      await tester.pumpWidget(const SizedBox.shrink());
      await boot(tester, width: width, scale: width == 390 ? 2 : 1);
      await openProfile(tester, width == 1440);
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byKey(const ValueKey('prism-profile-capture')),
        matchesGoldenFile(
          '../build/task12-review/profile-${width.toInt()}.png',
        ),
      );
    }
  }, skip: !const bool.fromEnvironment('PRISM_CAPTURE'));
}
