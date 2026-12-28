import 'package:flutter/material.dart';

import 'app.dart';
import 'services/framework_client.dart';
import 'services/stream_resolver.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  nativePlayback = true;
  runApp(const PlaybackCheck());
}

class PlaybackCheck extends StatefulWidget {
  const PlaybackCheck({super.key, this.server = ApiConfig.baseUrl});

  final String server;

  @override
  State<PlaybackCheck> createState() => _PlaybackCheckState();
}

class _PlaybackCheckState extends State<PlaybackCheck> {
  FrameworkClient? _client;

  void _start(String server) {
    setState(() => _client = FrameworkClient(baseUrl: server));
  }

  @override
  Widget build(BuildContext context) {
    if (_client != null) return WatchtoApp(client: _client);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(),
      home: Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Soul Watch · Playback check',
                    style: TextStyle(fontSize: 22),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Play the same video solo in both modes. Fully close and reopen this app to switch. Only B supports online invites.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: () => _start(''),
                    child: const Text('A · Room service off'),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: widget.server.isEmpty
                        ? null
                        : () => _start(widget.server),
                    child: const Text('B · Room service on'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
