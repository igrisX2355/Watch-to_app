import 'package:flutter/foundation.dart';

bool get isWindowsDesktop =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

String? parseRoomInvite(String input) {
  final text = input.trim();
  if (_roomInvitePattern.hasMatch(text)) return text.toUpperCase();
  final url = Uri.tryParse(text.contains('://') ? text : 'https://$text');
  if (url == null || url.scheme != 'https' || url.host != 'watchto.app' ||
      url.userInfo.isNotEmpty || url.hasPort) return null;
  final match = _roomInvitePath.firstMatch(url.path);
  return match?.group(1)?.toUpperCase();
}

final _roomInvitePattern = RegExp(r'^[a-f0-9]{16}$', caseSensitive: false);
final _roomInvitePath = RegExp(r'^/r/([a-fA-F0-9]{16})/?$');

String formatDuration(int seconds) {
  if (seconds < 0) seconds = 0;
  final h = seconds ~/ 3600;
  final m = (seconds % 3600) ~/ 60;
  final s = seconds % 60;
  final mm = m.toString().padLeft(h > 0 ? 2 : 1, '0');
  final ss = s.toString().padLeft(2, '0');
  return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
}

/// Extracts a YouTube video id from common URL shapes. Returns null if none.
String? youtubeVideoId(String input) {
  final text = input.trim();
  if (text.isEmpty) return null;
  if (RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(text)) return text;
  final patterns = <RegExp>[
    RegExp(r'(?:youtube\.com/watch\?(?:.*&)?v=)([A-Za-z0-9_-]{11})'),
    RegExp(r'(?:youtu\.be/)([A-Za-z0-9_-]{11})'),
    RegExp(r'(?:youtube\.com/embed/)([A-Za-z0-9_-]{11})'),
    RegExp(r'(?:youtube\.com/shorts/)([A-Za-z0-9_-]{11})'),
    RegExp(r'(?:youtube\.com/live/)([A-Za-z0-9_-]{11})'),
  ];
  for (final p in patterns) {
    final m = p.firstMatch(text);
    if (m != null) return m.group(1);
  }
  return null;
}

const _codeAlphabet = '23456789ABCDEFGHJKMNPQRSTUVWXYZ';

String generateRoomCode([int seed = 0]) {
  var x = seed == 0 ? DateTime.now().microsecondsSinceEpoch : seed;
  final buf = StringBuffer();
  for (var i = 0; i < 6; i++) {
    x = (x * 1103515245 + 12345) & 0x7fffffff;
    buf.write(_codeAlphabet[x % _codeAlphabet.length]);
  }
  return buf.toString();
}
