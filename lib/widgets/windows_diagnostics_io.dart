import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/diagnostics.dart';
import '../services/party_media.dart';

/// Sits outside Navigator so diagnostics remain reachable after player errors.
class WindowsDiagnosticsOverlay extends StatefulWidget {
  const WindowsDiagnosticsOverlay({
    super.key,
    required this.child,
    required this.media,
    required this.canTestPlayback,
    this.enabled,
  });
  final Widget child;
  final PartyMedia media;
  final bool Function() canTestPlayback;
  final bool? enabled;
  @override
  State<WindowsDiagnosticsOverlay> createState() =>
      _WindowsDiagnosticsOverlayState();
}

class _WindowsDiagnosticsOverlayState extends State<WindowsDiagnosticsOverlay> {
  bool _open = false;
  @override
  Widget build(BuildContext context) {
    if (!(widget.enabled ??
        (const bool.fromEnvironment('WATCHTO_DIAGNOSTICS') &&
            WindowsDiagnostics.instance.available))) {
      return widget.child;
    }
    return Stack(
      children: [
        widget.child,
        Positioned(
          right: 10,
          bottom: 10,
          child: Material(
            borderRadius: BorderRadius.circular(12),
            elevation: 4,
            child: TextButton.icon(
              onPressed: () => setState(() => _open = !_open),
              icon: const Icon(Icons.monitor_heart_outlined),
              label: const Text('Diagnostics'),
            ),
          ),
        ),
        if (_open)
          Positioned.fill(
            child: ColoredBox(
              color: Colors.black54,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: 700,
                      maxHeight: 680,
                    ),
                    child: Material(
                      borderRadius: BorderRadius.circular(16),
                      clipBehavior: Clip.antiAlias,
                      child: _DiagnosticPanel(
                        media: widget.media,
                        canTestPlayback: widget.canTestPlayback,
                        close: () => setState(() => _open = false),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _DiagnosticPanel extends StatefulWidget {
  const _DiagnosticPanel({
    required this.media,
    required this.close,
    required this.canTestPlayback,
  });
  final PartyMedia media;
  final VoidCallback close;
  final bool Function() canTestPlayback;
  @override
  State<_DiagnosticPanel> createState() => _DiagnosticPanelState();
}

class _DiagnosticPanelState extends State<_DiagnosticPanel> {
  final _diagnostics = WindowsDiagnostics.instance;
  List<String> _inputs = const [];
  String? _input;
  Map<String, dynamic> _probe = {};
  String? _message;
  Timer? _probeTimer, _fixtureTimer;
  bool _busy = false, _polling = false;
  int? _texture;
  int _fixtureGeneration = 0;
  HttpServer? _fixtureServer;
  static const _channel = MethodChannel('watchto/player');

  @override
  void initState() {
    super.initState();
    _input = widget.media.input;
    _diagnostics.addListener(_refresh);
    _loadInputs();
    _probeTimer = Timer.periodic(
      const Duration(milliseconds: 250),
      (_) => _poll(),
    );
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _loadInputs() async {
    try {
      final devices = await widget.media.discoverDevices();
      if (!mounted) return;
      setState(() {
        _inputs = (devices['inputs'] as List? ?? [])
            .whereType<String>()
            .toSet()
            .toList();
        if (!_inputs.contains(_input)) _input = null;
      });
    } catch (_) {
      if (mounted)
        setState(
          () => _message = 'Device discovery failed. See exported results.',
        );
    }
  }

  Future<void> _poll() async {
    if (_polling || !mounted) return;
    _polling = true;
    try {
      final state = await widget.media.diagnosticCommand('status');
      if (!mounted) return;
      setState(
        () => _probe = Map<String, dynamic>.from(state['probe'] as Map? ?? {}),
      );
      WindowsDiagnostics.record('voice.probe', _probe.cast<String, Object?>());
    } catch (_) {
      /* A missing DLL must not close the diagnostics panel. */
    } finally {
      _polling = false;
    }
  }

  Future<void> _testMic() async {
    if (widget.media.mic) {
      setState(() => _message = 'Mute voice before the local microphone test.');
      return;
    }
    final input = _input;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final result = await widget.media.diagnosticCommand('probeInput', {
        'input': input,
      });
      if (!mounted) {
        await widget.media.diagnosticCommand('stopProbe');
        return;
      }
      if (result['ok'] != true)
        setState(() => _message = 'Microphone test could not start.');
    } catch (_) {
      if (mounted) setState(() => _message = 'Microphone engine unavailable.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _fixture(bool software) async {
    if (!widget.canTestPlayback()) {
      setState(
        () => _message = 'Leave the current room or solo player before running the local video test.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    final generation = ++_fixtureGeneration;
    HttpServer? server;
    int? texture;
    try {
      await _closeFixture(invalidate: false);
      if (!mounted || generation != _fixtureGeneration) return;
      final asset = await rootBundle.load('assets/diagnostic-av.mp4');
      if (!mounted || generation != _fixtureGeneration) return;
      final bytes = asset.buffer.asUint8List(
        asset.offsetInBytes,
        asset.lengthInBytes,
      );
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      if (!mounted || generation != _fixtureGeneration) {
        await server.close(force: true);
        return;
      }
      _fixtureServer = server;
      server.listen((request) async {
        final response = request.response;
        if (request.uri.path != '/fixture.mp4' ||
            !{'GET', 'HEAD'}.contains(request.method)) {
          response.statusCode = 404;
        } else {
          final header = request.headers.value('range');
          final range = RegExp(r'^bytes=([0-9]+)-([0-9]*)$')
              .firstMatch(header ?? 'bytes=0-');
          final first = int.tryParse(range?[1] ?? '') ?? -1;
          final last = (int.tryParse(range?[2] ?? '') ?? bytes.length - 1)
              .clamp(0, bytes.length - 1);
          if (first < 0 || first > last) {
            response.statusCode = 416;
          } else {
            response.headers.contentType = ContentType('video', 'mp4');
            response.headers.set('Accept-Ranges', 'bytes');
            response.contentLength = last - first + 1;
            if (header != null) {
              response.statusCode = 206;
              response.headers.set(
                'Content-Range',
                'bytes $first-$last/${bytes.length}',
              );
            }
            if (request.method == 'GET')
              response.add(bytes.sublist(first, last + 1));
          }
        }
        await response.close();
      });
      final source = {
        'uri': 'http://127.0.0.1:${server.port}/fixture.mp4',
        'live': false,
        'mode': software ? 'software' : 'auto',
        'bitrate': 1000000,
        'control': {'playing': true, 'rate': 1, 'volume': .25, 'revision': 1},
      };
      texture = await _channel.invokeMethod<int>('gstOpen', [
        jsonEncode(source),
        software,
      ]);
      if (!mounted || generation != _fixtureGeneration) {
        if (texture != null)
          await _channel.invokeMethod<void>('detach', [texture]);
        await server.close(force: true);
        if (identical(_fixtureServer, server)) _fixtureServer = null;
        return;
      }
      setState(() => _texture = texture);
      WindowsDiagnostics.record('fixture.open', {
        'mode': software ? 'software' : 'auto',
      });
      var polling = false;
      _fixtureTimer = Timer.periodic(const Duration(milliseconds: 500), (
        _,
      ) async {
        if (polling || !mounted || _texture != texture) return;
        polling = true;
        try {
          final reply = await _channel.invokeListMethod<dynamic>('gstStatus', [
            texture,
          ]);
          if (reply != null) {
            final state =
                jsonDecode(reply.first as String) as Map<String, dynamic>;
            WindowsDiagnostics.record(
              'fixture.status',
              state.cast<String, Object?>(),
            );
            if (mounted && state['error'] != null)
              setState(() => _message = 'Fixture: ${state['error']}');
          }
        } catch (_) {
          /* Retain the panel if the player has already closed. */
        } finally {
          polling = false;
        }
      });
    } catch (_) {
      if (texture != null)
        await _channel
            .invokeMethod<void>('detach', [texture])
            .catchError((_) {});
      await server?.close(force: true);
      if (identical(_fixtureServer, server)) _fixtureServer = null;
      if (mounted && generation == _fixtureGeneration)
        setState(
          () => _message = 'Local player test failed. Export the capture.',
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _closeFixture({bool invalidate = true}) async {
    if (invalidate) _fixtureGeneration++;
    _fixtureTimer?.cancel();
    _fixtureTimer = null;
    final texture = _texture;
    final server = _fixtureServer;
    _texture = null;
    _fixtureServer = null;
    if (texture != null)
      await _channel.invokeMethod<void>('detach', [texture]).catchError((_) {});
    await server?.close(force: true);
  }

  @override
  void dispose() {
    _diagnostics.removeListener(_refresh);
    _probeTimer?.cancel();
    _fixtureTimer?.cancel();
    _closeFixture();
    widget.media.diagnosticCommand('stopProbe').ignore();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.all(22),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Windows diagnostics',
                style: TextStyle(fontSize: 22),
              ),
            ),
            IconButton(onPressed: widget.close, icon: const Icon(Icons.close)),
          ],
        ),
        const Text(
          'Capture up to 5 minutes. Reproduce the problem, then export. No audio recordings, chat, or credentials are collected.',
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          children: [
            FilledButton(
              onPressed: _diagnostics.running || _diagnostics.exporting
                  ? null
                  : _diagnostics.start,
              child: Text(
                _diagnostics.running ? 'Capturing…' : 'Start capture',
              ),
            ),
            OutlinedButton(
              onPressed: _diagnostics.exporting
                  ? null
                  : _diagnostics.stopAndExport,
              child: Text(
                _diagnostics.exporting ? 'Exporting…' : 'Stop and export',
              ),
            ),
          ],
        ),
        if (_diagnostics.exportedPath case final String path) ...[
          const SizedBox(height: 8),
          const Text('Send this ZIP back:'),
          SelectableText(path),
          TextButton(
            onPressed: () => Clipboard.setData(ClipboardData(text: path)),
            child: const Text('Copy path'),
          ),
        ],
        if (_diagnostics.failure case final String failure) Text(failure),
        const Divider(height: 30),
        const Text('Local microphone check · no relay or transmission'),
        DropdownButton<String>(
          isExpanded: true,
          value: _inputs.contains(_input) ? _input : '',
          items: [
            const DropdownMenuItem(
              value: '',
              child: Text('System default microphone'),
            ),
            for (final input in _inputs)
              DropdownMenuItem(
                value: input,
                child: Text(input, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (value) =>
              setState(() => _input = value == '' ? null : value),
        ),
        Wrap(
          spacing: 8,
          children: [
            OutlinedButton(
              onPressed: _busy ? null : _testMic,
              child: const Text('Test mic for 15 seconds'),
            ),
            TextButton(
              onPressed: _loadInputs,
              child: const Text('Refresh devices'),
            ),
          ],
        ),
        Text(
          'Capture: ${_probe['phase'] ?? 'off'} · callbacks: ${_probe['callbacks'] ?? 0}',
        ),
        LinearProgressIndicator(
          value: ((_probe['level'] as num?)?.toDouble() ?? 0).clamp(0, 1),
        ),
        if (_probe['category'] != null)
          Text(
            '${_probe['category']} at ${_probe['stage']} · code ${_probe['code'] ?? 'unavailable'}',
          ),
        const Divider(height: 30),
        const Text('Local video + quiet test tone · stop room playback first'),
        Wrap(
          spacing: 8,
          children: [
            OutlinedButton(
              onPressed: _busy ? null : () => _fixture(false),
              child: const Text('Test Automatic'),
            ),
            OutlinedButton(
              onPressed: _busy ? null : () => _fixture(true),
              child: const Text('Test Compatibility'),
            ),
            TextButton(
              onPressed: () async {
                await _closeFixture();
                if (mounted) setState(() {});
              },
              child: const Text('Stop test'),
            ),
          ],
        ),
        if (_texture case final int texture)
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Texture(textureId: texture),
          ),
        if (_message case final String message)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(message),
          ),
      ],
    ),
  );
}
