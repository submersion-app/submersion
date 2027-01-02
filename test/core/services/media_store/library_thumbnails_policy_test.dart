import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/media_store/library_thumbnails_policy.dart';
import 'package:submersion/features/media_store/domain/library_thumbnail_rule.dart';

import '../../../support/fake_app_settings_repository.dart';

void main() {
  late FakeAppSettingsRepository settings;

  setUp(() => settings = FakeAppSettingsRepository());

  LibraryThumbnailsPolicy policy({
    Future<String?> Function()? deviceId,
    PhotoLibraryKind? library = PhotoLibraryKind.apple,
  }) => LibraryThumbnailsPolicy(
    settings: settings,
    deviceId: deviceId ?? () async => 'me',
    library: library,
  );

  test('both switches start off', () async {
    expect(await policy().isOn(PhotoLibraryKind.apple), isFalse);
    expect(await policy().isOn(PhotoLibraryKind.android), isFalse);
    expect((await policy().rule()).isOff, isTrue);
  });

  test('each switch is stored on its own, under its own synced key', () async {
    await policy().set(PhotoLibraryKind.apple, true);
    expect(settings.values, {'media_library_thumbnails_only_apple': 'true'});
    expect(await policy().isOn(PhotoLibraryKind.apple), isTrue);
    expect(await policy().isOn(PhotoLibraryKind.android), isFalse);

    await policy().set(PhotoLibraryKind.android, true);
    await policy().set(PhotoLibraryKind.apple, false);
    expect(settings.values, {
      'media_library_thumbnails_only_apple': 'false',
      'media_library_thumbnails_only_android': 'true',
    });
  });

  test('the rule carries both switches, this device and its library', () async {
    await policy().set(PhotoLibraryKind.android, true);
    expect(
      await policy().rule(),
      const LibraryThumbnailRule(
        android: true,
        deviceId: 'me',
        library: PhotoLibraryKind.apple,
      ),
    );
  });

  test('an unreadable setting reads as off, so originals upload', () async {
    await policy().set(PhotoLibraryKind.apple, true);
    settings.throwOnRead = StateError('db gone');
    expect(await policy().isOn(PhotoLibraryKind.apple), isFalse);
    expect((await policy().rule()).isOff, isTrue);
  });

  test('an unknown device still gets a rule', () async {
    await policy().set(PhotoLibraryKind.apple, true);
    final rule = await policy(
      deviceId: () async => throw StateError('db gone'),
    ).rule();
    expect(rule.apple, isTrue);
    expect(rule.deviceId, isNull);
  });

  test('a failed write is rethrown', () {
    settings.throwOnWrite = StateError('disk full');
    expect(
      () => policy().set(PhotoLibraryKind.apple, true),
      throwsA(isA<StateError>()),
    );
  });
}
