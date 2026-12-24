import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/platform/browser_origin_storage.dart';
import 'package:submersion/core/providers/google_web_client_id_provider.dart';

void main() {
  // Every other test records the reload instead of running it.
  test('a changed client id reloads this tab only (#4167)', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(
      container.read(googleClientIdReloadProvider),
      BrowserOriginStorage.reloadPage,
    );
  });
}
