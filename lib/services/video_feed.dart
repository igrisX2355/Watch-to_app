import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';

typedef VideoPage = ({List<VideoItem> items, String? next});

class VideoFeed extends ChangeNotifier {
  VideoFeed(this.query, this._fetch);

  final String query;
  final Future<VideoPage> Function(String? cursor) _fetch;
  final items = <VideoItem>[];
  final _ids = <String>{};
  final _pages = <String>{};
  String? _cursor;
  bool _started = false;
  bool _disposed = false;
  bool loading = false;
  bool failed = false;
  bool get pending => !_started || loading;
  bool get hasMore => _cursor != null;
  static const _key = 'discover.firstPage';

  void restore(SharedPreferences preferences) {
    if (query.isNotEmpty || _started) return;
    try {
      final raw = preferences.getString(_key);
      if (raw == null) return;
      final list = jsonDecode(raw) as List;
      items.addAll(list.cast<Map<String, dynamic>>().map(VideoItem.fromMap));
    } catch (_) {
      items.clear();
    }
  }

  Future<void> _save() async {
    final data = jsonEncode([
      for (final video in items)
        {
          'id': video.id,
          'title': video.title,
          'channel': video.channel,
          'durationSec': video.durationSec,
          'thumbnail': video.thumbnail,
          'isLive': video.isLive,
        },
    ]);
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_key, data);
  }

  void start() {
    if (!_started) load();
  }

  Future<void> load() async {
    if (_disposed || loading || (_started && !failed && !hasMore)) return;
    _started = true;
    loading = true;
    failed = false;
    notifyListeners();
    try {
      final page = await _fetch(_cursor);
      if (_disposed) return;
      final first = _cursor == null;
      if (first && (page.items.isNotEmpty || page.next != null)) {
        items.clear();
        _ids.clear();
      }
      for (final video in page.items) {
        if (video.id.isNotEmpty && _ids.add(video.id)) items.add(video);
      }
      final next = page.next;
      _cursor = next != null && _pages.add(next) ? next : null;
      if (first &&
          query.isEmpty &&
          items.isNotEmpty &&
          items.first.fromYouTube) {
        _save().ignore();
      }
    } catch (_) {
      failed = true;
    } finally {
      loading = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
