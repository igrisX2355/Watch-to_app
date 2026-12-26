import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/models.dart';

/// Thrown when the RustyPipe backend can't be reached or returns an error.
class YtException implements Exception {
  const YtException(this.message);
  final String message;
  @override
  String toString() => 'YtException: $message';
}

/// Thin client for the local RustyPipe backend (`backend/`, default :8787).
///
/// Every call is a plain HTTP GET returning JSON. Use [offline] (or inject a
/// throwing client) to keep the rest of the app on the bundled demo catalog —
/// e.g. during widget tests or when the Rust binary isn't running.
class YtService {
  YtService({http.Client? client, String? baseUrl, this.offline = false})
      : _client = client ?? http.Client(),
        baseUrl = (baseUrl ?? _defaultBase()).replaceFirst(RegExp(r'/+$'), '');

  final http.Client _client;
  final String baseUrl;
  final bool offline;

  static String _defaultBase() {
    const override = String.fromEnvironment('WATCHTO_BACKEND');
    if (override.isNotEmpty) return override;
    if (kIsWeb) {
      // The web app is served from a browser; talk to the backend on the same
      // host (so LAN access keeps working) on the RustyPipe port.
      final base = Uri.base;
      final host = (base.host.isEmpty || base.host == '0.0.0.0') ? '127.0.0.1' : base.host;
      final scheme = base.scheme.isEmpty ? 'http' : base.scheme;
      return Uri(scheme: scheme, host: host, port: 8787).toString();
    }
    return 'http://127.0.0.1:8787';
  }

  static const Duration _timeout = Duration(seconds: 15);

  Uri _u(String path) => Uri.parse('$baseUrl$path');

  Future<dynamic> _getJson(String path) async {
    if (offline) throw const YtException('offline');
    final http.Response res;
    try {
      res = await _client.get(_u(path)).timeout(_timeout);
    } catch (e) {
      throw YtException('backend unreachable: $e');
    }
    if (res.statusCode != 200) {
      throw YtException('HTTP ${res.statusCode}');
    }
    final dynamic decoded;
    try {
      decoded = jsonDecode(utf8.decode(res.bodyBytes));
    } catch (e) {
      throw YtException('bad JSON: $e');
    }
    if (decoded is Map && decoded['error'] != null) {
      throw YtException('${decoded['error']}');
    }
    return decoded;
  }

  /// GET /health — true when the backend is responding.
  Future<bool> healthy() async {
    try {
      if (offline) return false;
      final res = await _client.get(_u('/health')).timeout(const Duration(seconds: 4));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// GET /api/trending
  Future<List<VideoItem>> trending() async {
    final data = await _getJson('/api/trending');
    return _videoList(data);
  }

  /// GET /api/search?q=
  Future<List<VideoItem>> search(String query) async {
    final data = await _getJson('/api/search?q=${Uri.encodeQueryComponent(query)}');
    return _videoList(data);
  }

  /// GET /api/video/{id}
  Future<VideoItem> video(String id) async {
    final data = await _getJson('/api/video/${Uri.encodeComponent(id)}');
    if (data is! Map<String, dynamic> || data['id'] != id) {
      throw const YtException('unexpected video payload');
    }
    return _videoList([data]).single;
  }

  List<VideoItem> _videoList(dynamic data) {
    if (data is! List) throw const YtException('unexpected list payload');
    return data.whereType<Map>().map((m) {
      final id = '${m['id'] ?? ''}';
      return VideoItem(
        id: id,
        title: '${m['title'] ?? 'Untitled'}',
        channel: '${m['channel'] ?? 'YouTube'}',
        durationSec: _asInt(m['durationSec']),
        posterSeed: id,
        fromYouTube: true,
        viewers: _asInt(m['viewers']),
        isLive: m['isLive'] == true,
        thumbnail: '${m['thumbnail'] ?? ''}',
      );
    }).where((v) => v.id.isNotEmpty).toList();
  }

  static int _asInt(Object? v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse('$v') ?? 0;
  }

  void close() => _client.close();
}
