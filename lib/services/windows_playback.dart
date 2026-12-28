import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';

import 'playback_relay.dart';
import 'windows_extractor.dart';

typedef _Text = Pointer<Utf8>;
typedef WindowsRequest = Future<dynamic> Function(
  String method,
  Map<String, Object> args,
);

class PlaybackJobs {
  PlaybackJobs(this.library)
    : start = library
          .lookupFunction<Uint64 Function(_Text), int Function(_Text)>(
            'watchto_start_v1',
          ),
      poll = library
          .lookupFunction<_Text Function(Uint64), _Text Function(int)>(
            'watchto_poll_v1',
          ),
      cancel = library
          .lookupFunction<Void Function(Uint64), void Function(int)>(
            'watchto_cancel_v1',
          ),
      status = library
          .lookupFunction<Uint16 Function(Uint64), int Function(int)>(
            'watchto_status_v1',
          ),
      free = library.lookupFunction<Void Function(_Text), void Function(_Text)>(
        'watchto_free_v1',
      );

  final DynamicLibrary library;
  final int Function(Pointer<Utf8>) start;
  final Pointer<Utf8> Function(int) poll;
  final void Function(int) cancel;
  final int Function(int) status;
  final void Function(Pointer<Utf8>) free;

  Future<Map<String, dynamic>> request(
    String method,
    Map<String, Object> args,
    bool Function() current, {
    void Function(int, List<String>)? onPrepared,
  }) async {
    final input = jsonEncode({...args, 'method': method}).toNativeUtf8();
    final int id;
    try {
      id = start(input);
    } finally {
      malloc.free(input);
    }
    if (id == 0) throw StateError('RUNTIME');
    var retained = false;
    final clock = Stopwatch()..start();
    try {
      while (current()) {
        if (clock.elapsed >= const Duration(seconds: 10)) {
          throw StateError('TIMEOUT');
        }
        final result = poll(id);
        if (result != nullptr) {
          try {
            final reply = jsonDecode(result.toDartString()) as Map;
            if (reply['error'] case final String reason) {
              throw StateError(reason);
            }
            final data = reply['data'] as Map<String, dynamic>;
            if (onPrepared != null) {
              onPrepared(id, List<String>.from(data['urls'] as List));
              retained = true;
            }
            return data;
          } finally {
            free(result);
          }
        }
        await Future<void>.delayed(const Duration(milliseconds: 16));
      }
      throw StateError('CANCELLED');
    } finally {
      if (!retained) cancel(id);
    }
  }
}

class WindowsRelay implements PlaybackRelay {
  WindowsRelay._(this._jobs, this._id, this.urls);
  final PlaybackJobs _jobs;
  final int _id;
  @override
  final List<String> urls;
  int? _failure;
  @override
  int get failure => _failure ?? _jobs.status(_id);

  @override
  void close() {
    if (_failure != null) return;
    _failure = failure;
    _jobs.cancel(_id);
  }

  static Future<WindowsRelay> prepare(
    PlaybackJobs jobs,
    Map<String, Object> args,
  ) async {
    late WindowsRelay relay;
    await jobs.request(
      'prepare',
      args,
      () => true,
      onPrepared: (id, urls) {
        relay = WindowsRelay._(jobs, id, urls);
      },
    );
    return relay;
  }
}

class WindowsPlayback {
  WindowsPlayback(this.jobs, this._compatibility);

  factory WindowsPlayback.load() {
    final legacy = WindowsExtractor().invoke;
    try {
      final folder = File(Platform.resolvedExecutable).parent.path;
      return WindowsPlayback(
        PlaybackJobs(DynamicLibrary.open('$folder\\watchto_playback.dll')),
        legacy,
      );
    } on ArgumentError {
      debugPrint('Playback DLL unavailable; using compatibility extractor');
      return WindowsPlayback(null, legacy);
    }
  }

  final PlaybackJobs? jobs;
  final WindowsRequest _compatibility;
  final _pending = <String, Set<Object>>{};

  Future<dynamic> invoke(String method, Map<String, Object> args) async {
    final native = jobs;
    final catalog = method == 'search' || method == 'trending';
    final key = catalog ? method : 'video:${args['id']}';
    if (method == 'invalidate') {
      _pending.remove(key);
      if (native == null) return _compatibility(method, args);
      return null;
    }
    final prefix = native == null ? 'java:' : 'rust:';
    final cursor = args['cursor'] as String?;
    if (cursor != null && !cursor.startsWith(prefix)) {
      throw StateError('INVALID_CURSOR');
    }
    final request = {
      ...args,
      if (cursor != null) 'cursor': cursor.substring(prefix.length),
    };
    if (catalog) _pending.remove(key);
    if (_pending.values.fold<int>(0, (count, set) => count + set.length) >=
        12) {
      throw StateError('RUNTIME');
    }
    final token = Object();
    (_pending[key] ??= {}).add(token);
    bool current() => _pending[key]?.contains(token) ?? false;
    try {
      final reply = native == null
          ? await _compatibility(method, request)
          : await native.request(method, request, current);
      if (!current()) throw StateError('CANCELLED');
      if (catalog && reply['next'] is String) {
        return {
          ...Map<String, dynamic>.from(reply as Map),
          'next': '$prefix${reply['next']}',
        };
      }
      return reply;
    } finally {
      final pending = _pending[key];
      if (pending != null && pending.remove(token) && pending.isEmpty) {
        _pending.remove(key);
      }
    }
  }
}
