import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/media_store/network_status_service.dart';
import 'package:submersion/features/media/data/parsers/manifest_format.dart';
import 'package:submersion/features/media/data/repositories/manifest_subscription_repository.dart';
import 'package:submersion/features/media/domain/value_objects/video_version.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/features/media/presentation/providers/network_sources_providers.dart';
import 'package:submersion/features/media/presentation/providers/video_quality_settings_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

/// The per-device defaults for original quality (issue #6158).
void main() {
  group('the stored choices', () {
    test('start at never and at the smaller copy', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final play = PlayOriginalsNotifier(prefs);
      final scan = ScanAtOriginalNotifier(prefs);
      addTearDown(play.dispose);
      addTearDown(scan.dispose);
      expect(play.state, PlayOriginals.never);
      expect(scan.state, isFalse);
    });

    test('are written and read back', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final play = PlayOriginalsNotifier(prefs);
      final scan = ScanAtOriginalNotifier(prefs);
      addTearDown(play.dispose);
      addTearDown(scan.dispose);
      await play.set(PlayOriginals.onWifi);
      await scan.set(true);
      expect(prefs.getString(SettingsKeys.playOriginals), 'onWifi');
      final playAgain = PlayOriginalsNotifier(prefs);
      final scanAgain = ScanAtOriginalNotifier(prefs);
      addTearDown(playAgain.dispose);
      addTearDown(scanAgain.dispose);
      expect(playAgain.state, PlayOriginals.onWifi);
      expect(scanAgain.state, isTrue);
    });

    test('a name this version does not know reads as never', () async {
      SharedPreferences.setMockInitialValues({
        SettingsKeys.playOriginals: 'sometimes',
      });
      final play = PlayOriginalsNotifier(await SharedPreferences.getInstance());
      addTearDown(play.dispose);
      expect(play.state, PlayOriginals.never);
    });
  });

  test('a network check that fails is no answer', () async {
    final container = ProviderContainer(
      overrides: [
        networkStatusProvider.overrideWithValue(
          () async => throw StateError('no plugin'),
        ),
      ],
    );
    addTearDown(container.dispose);
    expect(await container.read(networkKindProvider)(), isNull);

    final wifi = ProviderContainer(
      overrides: [
        networkStatusProvider.overrideWithValue(
          () async => NetworkKind.unmetered,
        ),
      ],
    );
    addTearDown(wifi.dispose);
    expect(await wifi.read(networkKindProvider)(), NetworkKind.unmetered);
  });

  group('the settings show where a server video can be', () {
    ManifestSubscription subscription(String url) => ManifestSubscription(
      id: url,
      manifestUrl: url,
      format: ManifestFormat.values.first,
      pollIntervalSeconds: 86400,
      isActive: true,
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );

    ProviderContainer container({
      Set<String> signedIn = const {},
      List<ManifestSubscription> subscriptions = const [],
      DeviceCapabilities? capabilities,
    }) {
      final c = ProviderContainer(
        overrides: [
          deviceCapabilitiesProvider.overrideWithValue(
            capabilities ?? currentDeviceCapabilities(),
          ),
          immichSignedInIdsProvider.overrideWith((ref) async => signedIn),
          manifestSubscriptionsProvider.overrideWith(
            (ref) async => subscriptions,
          ),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    Future<bool> shown(ProviderContainer c) =>
        c.read(serverVideosHereProvider.future);

    const share = 'https://nas.example.com:5001/mo/sharing/code1';

    test('with an Immich key here', () async {
      expect(await shown(container(signedIn: {'im1'})), isTrue);
    });

    test('with a Synology shared album subscribed', () async {
      expect(
        await shown(container(subscriptions: [subscription(share)])),
        isTrue,
      );
    });

    test('not with other subscriptions only, nor with nothing', () async {
      expect(
        await shown(
          container(
            subscriptions: [subscription('https://example.com/feed.json')],
          ),
        ),
        isFalse,
      );
      expect(await shown(container()), isFalse);
    });

    test('never in a browser', () async {
      expect(
        await shown(
          container(signedIn: {'im1'}, capabilities: DeviceCapabilities.web),
        ),
        isFalse,
      );
    });
  });
}
