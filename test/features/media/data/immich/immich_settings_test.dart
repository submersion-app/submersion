import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/media/data/immich/immich_settings.dart';

import '../../../../support/fake_keychain_storage.dart';

void main() {
  test(
    'the store keeps the connection in the keychain until cleared',
    () async {
      final keychain = InMemoryKeychain();
      final store = ImmichSettingsStore(storage: keychain);
      const settings = ImmichSettings(
        serverUrl: 'https://photos.example.com',
        apiKey: 'REPLACE_ME',
        minutesBefore: 10,
        minutesAfter: 90,
      );

      await store.save(settings);
      final loaded = await store.load();
      expect(loaded?.serverUrl, settings.serverUrl);
      expect(loaded?.apiKey, settings.apiKey);
      expect(loaded?.minutesBefore, 10);
      expect(loaded?.minutesAfter, 90);

      await store.clear();
      expect(await store.load(), isNull);
    },
  );

  test('an unreadable stored value reads as not connected', () {
    expect(ImmichSettings.tryParse('not json'), isNull);
    expect(ImmichSettings.tryParse('{"serverUrl": 1}'), isNull);
  });

  test('a value stored without minutes gets the default buffers', () {
    final settings = ImmichSettings.tryParse(
      '{"serverUrl": "https://photos.example.com", "apiKey": "REPLACE_ME"}',
    );
    expect(settings?.minutesBefore, 30);
    expect(settings?.minutesAfter, 60);
  });
}
