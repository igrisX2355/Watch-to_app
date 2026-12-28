import 'dart:async';

import 'package:flutter/material.dart';

import '../services/video_feed.dart';
import '../state/app_state.dart';

class VideoFeedView extends StatefulWidget {
  const VideoFeedView({
    super.key,
    required this.query,
    required this.builder,
    this.fillViewport = true,
    this.submission = 0,
  });

  final String query;
  final bool fillViewport;
  final int submission;
  final Widget Function(VideoFeed feed, ScrollController scroll) builder;

  @override
  State<VideoFeedView> createState() => _VideoFeedViewState();
}

class _VideoFeedViewState extends State<VideoFeedView> {
  final _scroll = ScrollController();
  VideoFeed? _feed;
  Timer? _debounce;
  int _checkedCount = 0;
  int _lastSubmission = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_nearEnd);
  }

  void _nearEnd() {
    final feed = _feed;
    if (feed != null && _scroll.hasClients &&
        _scroll.position.extentAfter < 500 &&
        feed.hasMore &&
        !feed.failed &&
        !feed.loading) {
      feed.load();
    }
  }

  void _reset() {
    _debounce?.cancel();
    _checkedCount = 0;
    if (_feed?.query.isNotEmpty == true) _feed!.dispose();
    _feed = null;
  }

  @override
  void didUpdateWidget(VideoFeedView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.query != oldWidget.query) _reset();
    if (widget.submission != oldWidget.submission && _feed != null) {
      _debounce?.cancel();
      final feed = _feed!;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && feed == _feed) feed.start();
      });
    }
  }

  @override
  void dispose() {
    _reset();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    if (_feed == null) {
      final feed = _feed = widget.query.isEmpty
          ? state.feed
          : state.videoFeed(widget.query);
      final submitted = widget.submission != _lastSubmission;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || feed != _feed) return;
        if (_scroll.hasClients && _scroll.offset != 0) _scroll.jumpTo(0);
        if (feed.query.isEmpty || submitted) {
          feed.start();
        } else {
          _debounce = Timer(const Duration(milliseconds: 120), feed.start);
        }
      });
    }
    _lastSubmission = widget.submission;
    final feed = _feed!;
    return ListenableBuilder(
      listenable: feed,
      builder: (context, _) {
        if (widget.fillViewport &&
            feed.hasMore &&
            !feed.pending &&
            !feed.failed &&
            feed.items.length > _checkedCount) {
          _checkedCount = feed.items.length;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted ||
                feed != _feed ||
                !_scroll.hasClients ||
                !widget.fillViewport) {
              return;
            }
            if (_scroll.position.maxScrollExtent == 0) _nearEnd();
          });
        }
        return widget.builder(feed, _scroll);
      },
    );
  }
}

class FeedFooter extends StatelessWidget {
  const FeedFooter(this.feed, {super.key});
  final VideoFeed feed;

  @override
  Widget build(BuildContext context) {
    if (feed.pending) {
      if (feed.items.isNotEmpty && !feed.hasMore) {
        return const SizedBox.shrink();
      }
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    if (!feed.failed && !feed.hasMore) return const SizedBox.shrink();
    return Center(
      child: TextButton(
        onPressed: feed.load,
        child: Text(
          feed.failed ? 'Could not load videos · Retry' : 'Load more',
        ),
      ),
    );
  }
}
