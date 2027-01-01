import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/party_media.dart';

class DesktopShareSurface extends StatefulWidget {
  const DesktopShareSurface({super.key, required this.media});
  final PartyMedia media;
  @override
  State<DesktopShareSurface> createState() => _DesktopShareSurfaceState();
}

class _DesktopShareSurfaceState extends State<DesktopShareSurface> {
  static const channel = MethodChannel('watchto/player');
  Timer? poll, retry;
  int? texture;
  double ratio = 16 / 9;
  int generation = 0, failures = 0;
  bool polling = false, ready = false;
  String? failure;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  Future<void> _open() async {
    final epoch = ++generation;
    try {
      final id = await channel.invokeMethod<int>('gstOpen', [
        jsonEncode({
          'uri': 'watchto://screen',
          'screen': true,
          'screen_session': widget.media.screenSession,
          'live': true,
          'bitrate': 0,
          'mode': 'auto',
          'control': {'playing': true, 'rate': 1.0, 'volume': 0.0},
        }),
        false,
      ]);
      if (!mounted || epoch != generation) {
        if (id != null) await channel.invokeMethod<void>('detach', [id]);
        return;
      }
      if (id == null) throw StateError('RUNTIME');
      setState(() {
        texture = id;
        failure = null;
      });
      poll = Timer.periodic(const Duration(milliseconds: 500), (_) async {
        if (polling) return;
        polling = true;
        try {
          final values = await channel
              .invokeListMethod<dynamic>('gstStatus', [id])
              .timeout(const Duration(seconds: 2));
          if (!mounted || epoch != generation) return;
          if (values == null || values.isEmpty) throw StateError('RUNTIME');
          final state = jsonDecode(values.first as String) as Map;
          if (state['error'] != null) throw StateError('DECODER');
          final width = (state['width'] as num?)?.toDouble() ?? 0;
          final height = (state['height'] as num?)?.toDouble() ?? 0;
          final nextRatio = width > 0 && height > 0 ? width / height : ratio;
          final nextReady = state['ready'] == true;
          if (nextReady) failures = 0;
          if (ratio != nextRatio || ready != nextReady) {
            setState(() {
              ratio = nextRatio;
              ready = nextReady;
            });
          }
        } catch (_) {
          if (mounted && epoch == generation) _recover();
        } finally {
          polling = false;
        }
      });
    } catch (_) {
      if (mounted && epoch == generation) _recover();
    }
  }

  void _recover() {
    generation++;
    poll?.cancel();
    retry?.cancel();
    final old = texture;
    texture = null;
    if (old != null) channel.invokeMethod<void>('detach', [old]).ignore();
    setState(() {
      ready = false;
      failure = 'Screen display interrupted. Reconnecting…';
    });
    if (++failures <= 3) {
      retry = Timer(Duration(milliseconds: 500 * failures), _open);
    } else {
      setState(() => failure = 'Could not display the shared screen.');
    }
  }

  @override
  void dispose() {
    generation++;
    poll?.cancel();
    retry?.cancel();
    if (texture != null)
      channel.invokeMethod<void>('detach', [texture]).ignore();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      if (texture != null)
        Center(
          child: AspectRatio(
            aspectRatio: ratio,
            child: Texture(textureId: texture!),
          ),
        ),
      if (!ready)
        Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                failure ?? 'Waiting for screen…',
                style: const TextStyle(color: Colors.white),
              ),
              if (failures > 3)
                TextButton(
                  onPressed: () {
                    failures = 0;
                    unawaited(_open());
                  },
                  child: const Text('Retry display'),
                ),
            ],
          ),
        ),
    ],
  );
}
