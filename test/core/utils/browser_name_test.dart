import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/utils/browser_name.dart';

void main() {
  const webKit = 'AppleWebKit/537.36 (KHTML, like Gecko)';
  const cases = {
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) $webKit '
            'Chrome/143.0.0.0 Safari/537.36':
        'Chrome 143',
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) $webKit '
            'Chrome/143.0.0.0 Safari/537.36 Edg/143.0.0.0':
        'Edge 143',
    'Mozilla/5.0 (X11; Linux x86_64) $webKit '
            'Chrome/142.0.0.0 Safari/537.36 OPR/126.0.0.0':
        'Opera 126',
    'Mozilla/5.0 (X11; Linux x86_64; rv:146.0) Gecko/20100101 Firefox/146.0':
        'Firefox 146',
    'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 '
            '(KHTML, like Gecko) Version/26.1 Safari/605.1.15':
        'Safari 26',
    'Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) '
            'AppleWebKit/605.1.15 (KHTML, like Gecko) CriOS/143.0.7499.38 '
            'Mobile/15E148 Safari/604.1':
        'Chrome 143',
    'Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) '
            'AppleWebKit/605.1.15 (KHTML, like Gecko) FxiOS/146.0 '
            'Mobile/15E148 Safari/605.1.15':
        'Firefox 146',
    'curl/8.7.1': 'Unknown browser',
    '': 'Unknown browser',
  };

  for (final MapEntry(key: userAgent, value: name) in cases.entries) {
    test('reads "$name" from "$userAgent"', () {
      expect(browserNameAndVersion(userAgent), name);
    });
  }
}
