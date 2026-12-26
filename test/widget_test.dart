import 'package:flutter_test/flutter_test.dart';
import 'package:watchto/utils/utils.dart';

void main() {
  group('formatDuration', () {
    test('formats minutes and seconds', () {
      expect(formatDuration(0), '0:00');
      expect(formatDuration(64), '1:04');
      expect(formatDuration(724), '12:04');
    });
    test('formats hours', () {
      expect(formatDuration(9840), '2:44:00');
    });
  });

  group('youtubeVideoId', () {
    test('parses watch urls', () {
      expect(youtubeVideoId('https://www.youtube.com/watch?v=dQw4w9WgXcQ'), 'dQw4w9WgXcQ');
      expect(youtubeVideoId('https://youtu.be/dQw4w9WgXcQ?t=10'), 'dQw4w9WgXcQ');
      expect(youtubeVideoId('https://www.youtube.com/shorts/dQw4w9WgXcQ'), 'dQw4w9WgXcQ');
    });
    test('returns null for invalid', () {
      expect(youtubeVideoId('not a link'), isNull);
      expect(youtubeVideoId(''), isNull);
    });
  });

  group('generateRoomCode', () {
    test('is six characters and unambiguous', () {
      final code = generateRoomCode(12345);
      expect(code.length, 6);
      expect(code.contains(RegExp(r'[01IO]')), false);
    });
  });
}
