// pre-push: scans .github/workflows/
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// All four jobs compile Runner, including the UIKit APIs in AppDelegate.
// A runtime availability check still needs the declarations in the SDK.
String _job(String workflow, String name) {
  final lines = File('.github/workflows/$workflow').readAsLinesSync();
  final start = lines.indexOf('  $name:');
  expect(start, isNonNegative, reason: 'Missing $name in $workflow');
  return lines
      .skip(start + 1)
      .takeWhile((line) => !RegExp(r'^  [\w-]+:').hasMatch(line))
      .join('\n');
}

void main() {
  for (final (workflow, job) in [
    ('ci.yaml', 'build-ios'),
    ('native-plugin-tests.yml', 'build-ios'),
    ('screenshots.yml', 'capture-ios'),
  ]) {
    test('$workflow uses the release iOS runner and Xcode', () {
      final release = _job('build-all.yml', 'build-ios');
      final source = _job(workflow, job);
      for (final key in ['runs-on', 'xcode-version']) {
        final setting = RegExp('^ +$key: +[^\\n]+', multiLine: true);
        final expected = setting.allMatches(release).single.group(0)!.trim();
        expect(setting.allMatches(source).single.group(0)!.trim(), expected);
      }
    });
  }
}
