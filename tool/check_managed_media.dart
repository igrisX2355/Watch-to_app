import 'dart:convert';
import 'dart:io';

import 'package:watchto/services/framework_client.dart';

Future<void> main() async {
  final build = await Process.run('cargo', [
    'test',
    '--locked',
    '--manifest-path',
    'framework/media/Cargo.toml',
    '--lib',
    '--no-run',
    '--message-format=json',
  ]);
  if (build.exitCode != 0) {
    stderr.write(build.stderr);
    exitCode = build.exitCode;
    return;
  }
  final executable =
      const LineSplitter()
              .convert(build.stdout as String)
              .map((line) => jsonDecode(line) as Map<String, dynamic>)
              .where(
                (event) =>
                    event['reason'] == 'compiler-artifact' &&
                    event['target']['name'] == 'watchto_media' &&
                    event['executable'] != null,
              )
              .single['executable']
          as String;
  final endpoint = Platform.environment['WATCHTO_API_URL'] ?? ApiConfig.baseUrl;
  if (endpoint.isEmpty) throw StateError('WATCHTO_API_URL required');
  final clients = {
    for (final role in ['host', 'guest'])
      role: FrameworkClient(baseUrl: endpoint),
  };
  final host = clients['host']!;
  String? cleanup;
  try {
    for (final entry in clients.entries) {
      final profile = await entry.value.createGuest(
        displayName: 'Media ${entry.key}',
        avatar: 'orbit',
      );
      entry.value.userId = profile.id;
    }
    final room = await host.createRoom(name: 'Temporary relay check');
    cleanup = room.id;
    await clients['guest']!.resolveInvite(room.invite);
    final grants = <String, dynamic>{};
    for (final entry in clients.entries) {
      final client = entry.value;
      await client.voice(room.id, false, true);
      final screen = await client.screen(room.id);
      final voice = await client.relay(room.id);
      for (final (kind, grant) in [('screen', screen), ('voice', voice)]) {
        final relay = Uri.parse(grant['url'] as String);
        if (grant['transport'] != 'moq' ||
            relay.scheme != 'https' ||
            relay.host.isEmpty ||
            !relay.path.endsWith('/rooms/${room.id}')) {
          throw StateError('Unexpected managed relay');
        }
        final parts = (grant['ticket'] as String).split('.');
        final claims = jsonDecode(
          utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
        );
        if (claims['root'] != relay.path.substring(1)) {
          stderr.writeln(
            '${entry.key} $kind: signed root differs from the relay path. '
            'Check the deployed framework archive.',
          );
          exitCode = 1;
        }
      }
      grants[entry.key] = {
        'screen': screen,
        'voice': {...voice, 'room': room.id, 'user': client.userId},
      };
    }
    final process = await Process.start(executable, [
      '--ignored',
      '--nocapture',
      'managed_delivery',
    ]);
    final output = process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
          if (line.startsWith('media task')) {
            const tasks = ['host screen', 'host voice', 'guest screen', 'guest voice'];
            final index = int.tryParse(line.split(' ')[2]);
            if (index != null && index >= 0 && index < tasks.length) {
              stdout.writeln(line.replaceFirst('media task $index', tasks[index]));
            }
          } else if (line.startsWith('screen received=') ||
              line.startsWith('test result:')) {
            stdout.writeln(line);
          }
        });
    final errors = process.stderr.drain<void>();
    process.stdin.writeln(jsonEncode(grants));
    await process.stdin.close();
    final result = await process.exitCode.timeout(
      const Duration(seconds: 30),
      onTimeout: () {
        process.kill();
        return 1;
      },
    );
    if (result != 0) exitCode = result;
    await errors;
    await output.cancel();
  } finally {
    try {
      if (cleanup != null) await host.closeRoom(cleanup);
    } finally {
      await Future.wait(
        clients.values.map((client) async {
          try {
            if (client.hasSession) await client.revokeSession();
          } finally {
            client.dispose();
          }
        }),
      );
    }
  }
}
