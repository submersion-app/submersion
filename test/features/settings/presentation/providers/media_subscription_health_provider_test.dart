import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/media/data/parsers/manifest_format.dart';
import 'package:submersion/features/media/data/repositories/manifest_subscription_repository.dart';
import 'package:submersion/features/media/data/synology/synology_album_source.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/data_health_providers.dart';

ManifestSubscription _sub(String name, String url, String? error) {
  final epoch = DateTime.utc(2026, 4, 28);
  return ManifestSubscription(
    id: name,
    manifestUrl: url,
    format: ManifestFormat.json,
    displayName: name,
    pollIntervalSeconds: 86400,
    isActive: true,
    createdAt: epoch,
    updatedAt: epoch,
    lastError: error,
  );
}

class _FakeRepo implements ManifestSubscriptionRepository {
  _FakeRepo(this.subs);
  final List<ManifestSubscription> subs;

  @override
  Stream<void> watchSubscriptionsChanges() => const Stream.empty();

  @override
  Future<List<ManifestSubscription>> listAllActive() async => subs;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} not stubbed');
}

/// A failing shared Synology album is reported apart from a failing feed,
/// so each is marked where it is listed (issue #5984).
void main() {
  Future<
    ({
      int count,
      String? needingPassword,
      String? failing,
      String? synologyFailing,
    })
  >
  read(List<ManifestSubscription> subs) async {
    final container = ProviderContainer(
      overrides: [
        manifestSubscriptionRepositoryProvider.overrideWithValue(
          _FakeRepo(subs),
        ),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(mediaSubscriptionHealthProvider, (_, _) {});
    addTearDown(sub.close);
    return container.read(mediaSubscriptionHealthProvider.future);
  }

  const share = 'https://nas.example.com/mo/sharing/code1';
  const feed = 'https://example.com/feed.json';

  test('a failing album and a failing feed are told apart', () async {
    final h = await read([
      _sub('Album', share, 'Synology error 150'),
      _sub('Feed', feed, 'HTTP 500'),
    ]);
    expect(h.synologyFailing, 'Album');
    expect(h.failing, 'Feed');
    expect(h.needingPassword, isNull);
    expect(h.count, 2);
  });

  test(
    'an album wanting its password is not also counted as failing',
    () async {
      final h = await read([
        _sub('Album', share, kSynologyPasswordMissingMessage),
      ]);
      expect(h.needingPassword, 'Album');
      expect(h.synologyFailing, isNull);
    },
  );
}
