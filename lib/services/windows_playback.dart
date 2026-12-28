import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';

import 'playback_relay.dart';

typedef _Text = Pointer<Utf8>;
typedef WindowsRequest = Future<Map<String, dynamic>> Function(
  String method,
  Map<String, Object> args,
  bool Function() current,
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
    final timeout = switch (method) {
      'resolve' ||
      'resolveTracks' ||
      'resolveHls' => const Duration(seconds: 19),
      _ => const Duration(seconds: 10),
    };
    try {
      while (current()) {
        if (clock.elapsed >= timeout) {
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
  WindowsPlayback(this.jobs) : _request = jobs?.request;

  @visibleForTesting
  WindowsPlayback.forTest(this._request) : jobs = null;

  factory WindowsPlayback.load() {
    try {
      final folder = File(Platform.resolvedExecutable).parent.path;
      return WindowsPlayback(
        PlaybackJobs(DynamicLibrary.open('$folder\\watchto_playback.dll')),
      );
    } on ArgumentError {
      return WindowsPlayback(null);
    }
  }

  final PlaybackJobs? jobs;
  final WindowsRequest? _request;
  final _pending = <String, Set<Object>>{};
  final _invalidating = <String, Future<void>>{};

  Future<dynamic> invoke(String method, Map<String, Object> args) async {
    final native = _request;
    if (native == null) throw StateError('RUNTIME');
    final catalog = method == 'search' || method == 'trending';
    final key = catalog ? method : 'video:${args['id']}';
    if (method == 'invalidate') {
      _pending.remove(key);
      return _invalidating.putIfAbsent(key, () {
        return native(method, args, () => true).then<void>((_) {}).whenComplete(
          () {
            _invalidating.remove(key);
          },
        );
      });
    }
    const prefix = 'rust:';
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
      final invalidation = _invalidating[key];
      if (invalidation != null) await invalidation;
      if (!current()) throw StateError('CANCELLED');
      final reply = await native(method, request, current);
      if (!current()) throw StateError('CANCELLED');
      if (catalog && reply['next'] is String) {
        return {...reply, 'next': '$prefix${reply['next']}'};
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
