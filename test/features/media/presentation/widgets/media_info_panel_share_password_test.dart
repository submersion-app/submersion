import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/data/parsers/manifest_format.dart';
import 'package:submersion/features/media/data/repositories/manifest_subscription_repository.dart';
import 'package:submersion/features/media/data/services/media_item_verifier.dart';
import 'package:submersion/features/media/data/services/media_serving_recorder.dart';
import 'package:submersion/features/media/data/services/network_credentials_service.dart';
import 'package:submersion/features/media/data/services/subscription_poller.dart';
import 'package:submersion/features/media/data/synology/synology_share_link.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/verify_result.dart';
import 'package:submersion/features/media/presentation/providers/media_provenance_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/media/presentation/providers/url_tab_providers.dart';

import 'media_info_panel_harness.dart';

const _albumA = 'https://nas.example.com/mo/sharing/codeA';
const _albumB = 'https://nas.example.com/mo/sharing/codeB';

ManifestSubscription _album(String id, String url) {
  final epoch = DateTime.utc(2026, 4, 28);
  return ManifestSubscription(
    id: id,
    manifestUrl: url,
    format: ManifestFormat.json,
    displayName: 'Album $id',
    pollIntervalSeconds: 86400,
    isActive: true,
    createdAt: epoch,
    updatedAt: epoch,
  );
}

class _Repo implements ManifestSubscriptionRepository {
  final List<ManifestSubscription> subs = [
    _album('a', _albumA),
    _album('b', _albumB),
  ];

  @override
  Future<List<ManifestSubscription>> listAll() async => subs;

  @override
  Future<ManifestSubscription?> getById(String id) async =>
      subs.where((s) => s.id == id).firstOrNull;

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Credentials implements NetworkCredentialsService {
  final Map<String, String?> saved = {};

  @override
  Future<void> save({
    required String hostname,
    required String authType,
    String? username,
    String? password,
    String? token,
    String? displayName,
  }) async => saved[hostname] = password;

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Poller implements SubscriptionPoller {
  final List<String> polled = [];

  @override
  Future<bool> pollNow(String subscriptionId, DateTime now) async {
    polled.add(subscriptionId);
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// Finds the photo once the password of the album its URL opens is saved.
class _Verifier implements MediaItemVerifier {
  _Verifier(this.credentials);

  final _Credentials credentials;

  @override
  Future<VerifyResult> verify(MediaItem item) async {
    final share = SynologyShareLink.tryParseApiUri(Uri.parse(item.url!))!;
    final key = NetworkCredentialsService.synologyShareKey(share);
    return credentials.saved.containsKey(key)
        ? VerifyResult.available
        : VerifyResult.unauthenticated;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// Check now on a shared album's photo that this device has no password for
/// (issue #5983): it asks for the album whose link the photo uses.
void main() {
  late _Credentials credentials;
  late _Poller poller;

  setUp(() {
    credentials = _Credentials();
    poller = _Poller();
  });

  /// Checks a photo of album [subscriptionId] whose URL opens [shownBy], and
  /// answers the password dialog.
  Future<void> check(
    WidgetTester tester, {
    required String subscriptionId,
    required String shownBy,
    required String asksFor,
  }) async {
    final url = SynologyShareLink.tryParseShareUrl(
      shownBy,
    )!.originalUri(id: 1, cacheKey: '1_1').toString();
    await pumpInfoPanel(
      tester,
      infoPanelItem(
        sourceType: MediaSourceType.manifestEntry,
        platformAssetId: null,
      ).copyWith(url: url, subscriptionId: subscriptionId),
      recorder: MediaServingRecorder(),
      extra: [
        manifestSubscriptionRepositoryProvider.overrideWithValue(_Repo()),
        networkCredentialsServiceProvider.overrideWithValue(credentials),
        subscriptionPollerProvider.overrideWithValue(poller),
        mediaItemVerifierProvider.overrideWithValue(_Verifier(credentials)),
      ],
    );
    await tester.tap(find.text('Check now'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text(asksFor),
      ),
      findsOneWidget,
    );
    await tester.enterText(
      find.byKey(const Key('synologyPasswordDialogField')),
      'test-password',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }

  testWidgets('asks for the album the photo is shown through', (tester) async {
    await check(
      tester,
      subscriptionId: 'a',
      shownBy: _albumB,
      asksFor: 'Album b',
    );

    expect(credentials.saved.keys, ['nas.example.com/mo/sharing/codeB']);
    expect(poller.polled, ['b']);
    expect(find.text('Source found'), findsOneWidget);
  });

  testWidgets('asks for the photo\'s own album when its link opens it', (
    tester,
  ) async {
    await check(
      tester,
      subscriptionId: 'a',
      shownBy: _albumA,
      asksFor: 'Album a',
    );

    expect(credentials.saved.keys, ['nas.example.com/mo/sharing/codeA']);
    expect(poller.polled, ['a']);
  });
}
