import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:splitify/core/config/app_info.dart';

void main() {
  test('appVersion matches the pubspec version name (phase 19 T6)', () {
    final line = File('pubspec.yaml').readAsLinesSync().firstWhere((l) => l.startsWith('version:'));
    final name = line.substring('version:'.length).trim().split('+').first;
    expect(appVersion, name);
  });

  test('every APK of this version updates every 0.2.0 APK (S-480)', () {
    // 0.2.0 was 0.2.0+3: universal 3, split-per-abi adds 1000 x ABI (armeabi-v7a 1, arm64-v8a 2, x86_64 4),
    // so its highest code is the x86_64 split, 4003. The universal APK of this version (code = build number)
    // and every split (1000 x ABI + build number) must be above it, or Android refuses it as a downgrade.
    final line = File('pubspec.yaml').readAsLinesSync().firstWhere((l) => l.startsWith('version:'));
    final build = int.parse(line.substring('version:'.length).trim().split('+').last);
    const highest020 = 4 * 1000 + 3;
    expect(build, greaterThan(highest020));
    for (final abi in [1, 2, 4]) {
      expect(abi * 1000 + build, greaterThan(highest020));
    }
  });

  test('project links point at the public repository', () {
    expect(privacyUrl, startsWith(repoUrl));
    expect(issuesUrl, startsWith(repoUrl));
    expect(Uri.parse(privacyUrl).isAbsolute, isTrue);
  });
}
