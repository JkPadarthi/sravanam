import 'package:flutter_test/flutter_test.dart';
import 'package:sravanam/downloads.dart';
import 'package:sravanam/player.dart';

void main() {
  group('coverExtFor', () {
    test('maps the image types the archive serves', () {
      expect(coverExtFor('image/png'), 'png');
      expect(coverExtFor('image/jpeg'), 'jpg');
      expect(coverExtFor('image/webp'), 'webp');
    });

    test('ignores parameters and case', () {
      expect(coverExtFor('Image/PNG; charset=binary'), 'png');
      expect(coverExtFor(' image/webp ;q=1'), 'webp');
    });

    test('defaults to jpg for anything else', () {
      expect(coverExtFor(null), 'jpg');
      expect(coverExtFor(''), 'jpg');
      expect(coverExtFor('application/octet-stream'), 'jpg');
    });

    test('file name carries the art key', () {
      expect(coverFileName('s12', 'image/png'), 'cover_s12.png');
      expect(coverFileName('b21', null), 'cover_b21.jpg');
    });
  });

  group('artUriFor', () {
    final remote = Uri.parse('https://example.org/catalog/series/7/cover?v=1');
    final local = Uri.file('/data/downloads/cover_7.jpg');

    test('prefers the cached file', () {
      expect(
        artUriFor(local: local, remote: remote),
        'file:///data/downloads/cover_7.jpg',
      );
    });

    test('falls back to the remote cover', () {
      expect(artUriFor(remote: remote), remote.toString());
    });

    test('no cover at all is null', () {
      expect(artUriFor(), isNull);
    });
  });
}
