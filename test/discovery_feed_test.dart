import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watchto/app.dart';
import 'package:watchto/services/stream_resolver.dart';
import 'package:watchto/services/video_feed.dart';
import 'package:watchto/soul_night/appearance.dart';
import 'package:watchto/models/models.dart';
import 'package:watchto/widgets/cards.dart';

void main() {
  const channel = MethodChannel('watchto/stream');
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = binding.defaultBinaryMessenger;
  setUp(() {
    nativePlayback = true;
    SharedPreferences.setMockInitialValues({
      'displayName': 'Tester',
      AppearanceController.preferenceKey: '{"experience":"classic"}',
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    nativePlayback = false;
  });

  Map<String, dynamic> page(
    String prefix,
    int first,
    int count, [
    String? next,
  ]) => {
    'items': List.generate(
      count,
      (index) => {
        'id': '$prefix-${first + index}',
        'title': '$prefix ${first + index}',
      },
    ),
    'next': next,
  };

  test(
    'one request at a time, retry keeps results and reuses failed cursor',
    () async {
      final requests = <String?>[];
      final more = Completer<VideoPage>();
      final first = VideoItem.fromMap({'id': 'first'});
      final second = VideoItem.fromMap({'id': 'second'});
      final feed = VideoFeed('test', (cursor) async {
        requests.add(cursor);
        if (cursor == null) return (items: [first], next: 'more');
        if (requests.length == 2) throw TimeoutException('retry');
        return more.future;
      });
      addTearDown(feed.dispose);
      await feed.load();
      await feed.load();
      expect(feed.failed, isTrue);
      expect(feed.items, [first]);
      final retry = feed.load();
      await feed.load();
      more.complete((items: [first, second], next: null));
      await retry;
      await feed.load();
      expect(requests, [null, 'more', 'more']);
      expect(feed.items, [first, second]);
      expect(feed.failed, isFalse);
    },
  );

  testWidgets(
    'short result pages fill the window and stale searches cannot replace them',
    (tester) async {
      final stale = Completer<dynamic>();
      messenger.setMockMethodCallHandler(channel, (call) async {
        final query = call.arguments['query'] as String;
        if (query.isEmpty) return page('Feed', 0, 20);
        if (query == 'Old') return stale.future;
        if (call.arguments['cursor'] == null) return page('New', 0, 1, 'more');
        return page('New', 1, 19);
      });
      await tester.pumpWidget(const WatchtoApp());
      await tester.pumpAndSettle();
      for (final query in ['Old', 'New']) {
        await tester.enterText(find.byType(TextField).first, query);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
      }
      stale.complete(page('Old', 0, 10));
      await tester.pumpAndSettle();
      expect(find.text('New 1'), findsOneWidget);
      expect(find.text('Old 0'), findsNothing);
    },
  );

  testWidgets(
    'cold start never claims an empty search, warm start shows cached feed',
    (tester) async {
      final first = Completer<dynamic>();
      final refresh = Completer<dynamic>();
      var calls = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        return ++calls == 1 ? first.future : refresh.future;
      });
      await tester.pumpWidget(const WatchtoApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.textContaining('Nothing matched'), findsNothing);
      first.complete(page('Saved', 0, 24, 'second'));
      await tester.pumpAndSettle();
      expect(find.text('Saved 0'), findsOneWidget);
      expect(find.byType(VideoCard).evaluate().length, lessThan(24));
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(const WatchtoApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Saved 0'), findsOneWidget);
      expect(calls, 2);
      refresh.complete(page('Fresh', 0, 24));
      await tester.pumpAndSettle();
      expect(find.text('Fresh 0'), findsOneWidget);
    },
  );

  testWidgets('feed and search append distinct pages on scroll, stop at end', (
    tester,
  ) async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      final query = call.arguments['query'] as String;
      final key = query.isEmpty ? 'Feed' : query;
      final cursor = call.arguments['cursor'];
      calls.add('$key:$cursor');
      if (cursor == null) return page(key, 0, 24, 'more');
      return page(key, 23, 5);
    });
    await tester.pumpWidget(const WatchtoApp());
    await tester.pumpAndSettle();
    for (final query in ['Feed', 'Space']) {
      if (query == 'Space') {
        await tester.enterText(find.byType(TextField).first, query);
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pumpAndSettle();
      }
      final scroll = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      for (var step = 0; step < 3; step++) {
        scroll.position.jumpTo(scroll.position.maxScrollExtent);
        await tester.pumpAndSettle();
      }
      expect(find.text('$query 27'), findsOneWidget);
      expect(find.text('$query 23').evaluate().length, lessThanOrEqualTo(1));
      scroll.position.jumpTo(0);
      await tester.pumpAndSettle();
    }
    expect(calls, ['Feed:null', 'Feed:more', 'Space:null', 'Space:more']);
  });
}
