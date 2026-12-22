import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_catalogue_providers.dart';

/// The bundled catalogue (issue #5118): an asset that cannot be read gives
/// no text rather than an error, so the app falls back to the downloaded
/// copy or an empty catalogue.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an unreadable bundled asset reads as no text', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    // A cached copy from another test would answer without the channel.
    rootBundle.evict(kBundledEquipmentCataloguePath);
    messenger.setMockMessageHandler('flutter/assets', (_) async => null);
    addTearDown(() {
      messenger.setMockMessageHandler('flutter/assets', null);
      rootBundle.evict(kBundledEquipmentCataloguePath);
    });

    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(
      await container.read(equipmentCatalogueBundledTextProvider.future),
      isNull,
    );
  });
}
