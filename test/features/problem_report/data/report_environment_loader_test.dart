import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/log_environment.dart';
import 'package:submersion/features/problem_report/data/report_environment_loader.dart';

LogEnvironment _captured({
  required String platform,
  required String osVersion,
}) => LogEnvironment(
  appVersion: '1.8.9.10192',
  platform: platform,
  osVersion: osVersion,
  locale: 'de_DE',
  buildMode: 'release',
  capturedAt: DateTime.utc(2026, 12, 22),
);

void main() {
  test('passes a native system through', () {
    final env = reportEnvironmentFrom(
      _captured(platform: 'android', osVersion: '16'),
    );

    expect(env.appVersion, '1.8.9.10192');
    expect(env.platform, 'android');
    expect(env.osVersion, '16');
  });

  test('names the browser instead of sending the user agent', () {
    final env = reportEnvironmentFrom(
      _captured(
        platform: 'web',
        osVersion: 'Mozilla/5.0 (X11; Linux x86_64) Firefox/146.0',
      ),
    );

    expect(env.platform, 'web');
    expect(env.osVersion, 'Firefox 146');
  });

  test('cuts a system version the relay would refuse as too long', () {
    final env = reportEnvironmentFrom(
      _captured(platform: 'linux', osVersion: 'x' * 180),
    );

    expect(env.osVersion, 'x' * 100);
  });
}
