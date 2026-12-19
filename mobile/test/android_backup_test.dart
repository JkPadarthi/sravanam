import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// THREAT_MODEL S-03 / G-11: the session tokens must never leave the phone in
/// an adb, cloud or device-to-device backup. A regression here is silent on a
/// device, so the manifest is checked as text.
void main() {
  test('the manifest turns every kind of backup off', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest, contains('android:allowBackup="false"'));
    expect(manifest, contains('android:fullBackupContent="false"'));
    expect(manifest, contains('android:dataExtractionRules="@xml/data_extraction_rules"'));
  });

  test('the data-extraction rules exclude everything from cloud backup and transfer', () {
    final rules = File('android/app/src/main/res/xml/data_extraction_rules.xml').readAsStringSync();
    for (final section in ['cloud-backup', 'device-transfer']) {
      final body = RegExp('<$section>(.*?)</$section>', dotAll: true).firstMatch(rules)?.group(1);
      expect(body, isNotNull, reason: section);
      for (final domain in ['root', 'file', 'database', 'sharedpref', 'external']) {
        expect(body, contains('<exclude domain="$domain" path="." />'), reason: '$section/$domain');
      }
      expect(body, isNot(contains('<include')), reason: section);
    }
  });
}
