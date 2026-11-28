import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sravanam/config.dart';
import 'package:sravanam/strings.dart';

void main() {
  group('Config', () {
    test('pins the single production host over HTTPS', () {
      expect(Config.apiBase, 'https://sravanam.98487840.xyz');
      expect(Config.apiBase.startsWith('https://'), isTrue);
      expect(Config.apiBase.endsWith('/'), isFalse);
    });

    test('app version matches the release it ships as', () {
      // Read the real version instead of keeping a third copy of it here, so a
      // release bump has one fewer place to forget.
      final pubspec = File('pubspec.yaml').readAsStringSync();
      final match = RegExp(r'^version:\s*([0-9]+\.[0-9]+\.[0-9]+)', multiLine: true)
          .firstMatch(pubspec);
      expect(match, isNotNull, reason: 'pubspec.yaml has no version line');
      expect(Config.version, match!.group(1));
    });
  });

  group('clock', () {
    test('mm:ss under an hour, h:mm:ss above', () {
      expect(clock(0), '0:00');
      expect(clock(65), '1:05');
      expect(clock(754), '12:34');
      expect(clock(3723), '1:02:03');
    });

    test('negative and non-finite input clamp to zero', () {
      expect(clock(-10), '0:00');
      expect(clock(double.nan), '0:00');
    });
  });

  group('humanDuration', () {
    test('hours and minutes in English', () {
      const s = S(Lang.en);
      expect(humanDuration(149659.7, s), '41 h 34 min');
      expect(humanDuration(600, s), '10 min');
      expect(humanDuration(7200, s), '2 h');
    });

    test('Telugu words', () {
      const s = S(Lang.te);
      expect(humanDuration(600, s), '10 నిమి');
      expect(humanDuration(7200, s), '2 h');
    });
  });

  group('episodeCount', () {
    test('singular and plural in English', () {
      const s = S(Lang.en);
      expect(episodeCount(s, 1), '1 episode');
      expect(episodeCount(s, 7), '7 episodes');
    });

    test('Telugu uses one form', () {
      const s = S(Lang.te);
      expect(episodeCount(s, 7), '7 భాగాలు');
    });
  });

  group('S', () {
    test('translates, and falls back to English for unmapped keys', () {
      expect(const S(Lang.te).call('library'), 'గ్రంథాలయం');
      // 'retry' exists in both maps; 'a11yAvatar' only in English.
      expect(const S(Lang.te).call('a11yAvatar'), 'Account');
      expect(const S(Lang.en).call('library'), 'Library');
      expect(const S(Lang.en).call('no-such-key'), 'no-such-key');
    });

    test('status labels come from the API vocabulary', () {
      const s = S(Lang.en);
      expect(s.status('open'), 'Open');
      expect(s.status('declined'), 'Declined');
      expect(s.status('weird'), 'weird');
    });
  });
}
