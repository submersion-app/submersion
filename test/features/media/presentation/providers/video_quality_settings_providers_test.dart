import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/media_store/network_status_service.dart';
import 'package:submersion/features/media/data/parsers/manifest_format.dart';
import 'package:submersion/features/media/data/repositories/manifest_subscription_repository.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/synology/synology_share_link.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/video_version.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/features/media/presentation/providers/video_quality_settings_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/test_database.dart';
import '../../../../helpers/wait_until.dart';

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
    setUp(setUpTestDatabase);
    tearDown(tearDownTestDatabase);

    ProviderContainer container({
      Set<String> signedIn = const {},
      DeviceCapabilities? capabilities,
    }) {
      final c = ProviderContainer(
        overrides: [
          deviceCapabilitiesProvider.overrideWithValue(
            capabilities ?? currentDeviceCapabilities(),
          ),
          immichSignedInIdsProvider.overrideWith((ref) async => signedIn),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    Future<bool> shown(ProviderContainer c) =>
        c.read(serverVideosHereProvider.future);

    Future<ManifestSubscription> add(String url, {bool subscribed = true}) =>
        ManifestSubscriptionRepository().createSubscription(
          manifestUrl: url,
          format: ManifestFormat.json,
          isActive: subscribed,
        );

    const share = 'https://nas.example.com:5001/mo/sharing/code1';

    test('with an Immich key here', () async {
      expect(await shown(container(signedIn: {'im1'})), isTrue);
    });

    test('with a Synology shared album subscribed', () async {
      await add(share);
      expect(await shown(container()), isTrue);
    });

    test('with one added without subscribing to it', () async {
      await add(share, subscribed: false);
      expect(await shown(container()), isTrue);
    });

    test('as soon as an album is added', () async {
      final c = container();
      c.listen(serverVideosHereProvider, (_, _) {});
      expect(await shown(c), isFalse);
      await add(share, subscribed: false);
      await waitUntil(() => shown(c));
    });

    MediaItem albumVideo(String url) => MediaItem(
      id: '',
      mediaType: MediaType.video,
      sourceType: MediaSourceType.manifestEntry,
      url: url,
      takenAt: DateTime.utc(2026),
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
    final stream = SynologyShareLink.tryParseShareLink(
      Uri.parse(share),
    )!.streamUri(id: 7, cacheKey: '7_1').toString();

    test('with an album\'s videos, which stay when its subscription is '
        'deleted', () async {
      final album = await add(share);
      await MediaRepository().createMedia(albumVideo(stream));
      final c = container();
      c.listen(serverVideosHereProvider, (_, _) {});
      expect(await shown(c), isTrue);
      await ManifestSubscriptionRepository().deleteById(album.id);
      await pumpEventQueue();
      expect(await shown(c), isTrue);
    });

    test('as soon as such a video arrives', () async {
      final c = container();
      c.listen(serverVideosHereProvider, (_, _) {});
      expect(await shown(c), isFalse);
      await MediaRepository().createMedia(albumVideo(stream));
      await waitUntil(() => shown(c));
    });

    test('not with videos that have one version', () async {
      await MediaRepository().createMedia(
        albumVideo('https://example.com/a.mp4'),
      );
      expect(await shown(container()), isFalse);
    });

    test('not with other subscriptions only, nor with nothing', () async {
      expect(await shown(container()), isFalse);
      await add('https://example.com/feed.json');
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
