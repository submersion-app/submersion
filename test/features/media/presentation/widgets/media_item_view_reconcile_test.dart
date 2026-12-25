import 'dart:convert';
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/resolvers/media_store_resolver.dart';
import 'package:submersion/features/media_store/data/media_cache_store.dart';
import 'package:submersion/core/services/media_store/media_object_store.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';
import 'package:submersion/features/media/data/services/media_source_resolver_registry.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/services/media_source_resolver.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/domain/value_objects/verify_result.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/media/presentation/widgets/media_item_view.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/global_test_defaults.dart';
import '../support/capturing_media_repository.dart';

/// A 1x1 transparent PNG, so Image.memory has something it can decode.
final Uint8List _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg==',
);

class _FixedResolver implements MediaSourceResolver {
  _FixedResolver(this.data);

  final MediaSourceData data;

  @override
  MediaSourceType get sourceType => MediaSourceType.platformGallery;

  @override
  bool canResolveOnThisDevice(MediaItem item) => true;

  @override
  Future<MediaSourceData> resolve(MediaItem item) async => data;

  @override
  Future<MediaSourceData> resolveThumbnail(
    MediaItem item, {
    required Size target,
  }) => resolve(item);

  @override
  Future<VerifyResult> verify(MediaItem item) async => VerifyResult.available;
}

/// Stands in for the store runtime so the fallback can SUCCEED, which is the
/// only way to reach the case where what reached the screen and what the
/// origin reported disagree.
class _FakeStoreResolver implements MediaStoreResolver {
  _FakeStoreResolver(this.remote);

  final MediaSourceData? remote;

  @override
  Future<MediaSourceData?> tryResolveRemote(
    MediaItem item, {
    required bool thumbnail,
  }) async => remote;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not stubbed');
}

class _FakeObjectStore implements MediaObjectStore {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not stubbed');
}

class _FakeCacheStore implements MediaCacheStore {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not stubbed');
}

MediaStoreRuntime _runtimeServing(MediaSourceData? remote) => MediaStoreRuntime(
  storeId: 'store-1',
  store: _FakeObjectStore(),
  cache: _FakeCacheStore(),
  resolver: _FakeStoreResolver(remote),
);

/// Carries the stamps `_resolveInner` requires before it will consult the
/// store at all (contentHash plus a confirmed upload).
MediaItem _storeBackedItem({bool isOrphaned = false}) => MediaItem(
  id: 'x',
  mediaType: MediaType.photo,
  sourceType: MediaSourceType.platformGallery,
  isOrphaned: isOrphaned,
  contentHash: 'abc123',
  remoteUploadedAt: DateTime.utc(2026, 2),
  takenAt: DateTime.utc(2026, 1, 1),
  createdAt: DateTime.utc(2026, 1, 1),
  updatedAt: DateTime.utc(2026, 1, 1),
);

MediaItem _item({bool isOrphaned = false}) => MediaItem(
  id: 'x',
  mediaType: MediaType.photo,
  sourceType: MediaSourceType.platformGallery,
  isOrphaned: isOrphaned,
  takenAt: DateTime.utc(2026, 1, 1),
  createdAt: DateTime.utc(2026, 1, 1),
  updatedAt: DateTime.utc(2026, 1, 1),
);

Future<void> _pump(
  WidgetTester tester, {
  required MediaSourceData data,
  required MediaRepository repository,
  bool isOrphaned = false,
  MediaItem? item,
  MediaStoreRuntime? runtime,
  bool settle = true,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        mediaSourceResolverRegistryProvider.overrideWithValue(
          MediaSourceResolverRegistry({
            MediaSourceType.platformGallery: _FixedResolver(data),
          }),
        ),
        mediaRepositoryProvider.overrideWithValue(repository),
        mediaStoreRuntimeProvider.overrideWith((ref) async => runtime),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 140,
              height: 140,
              child: MediaItemView(
                item: item ?? _item(isOrphaned: isOrphaned),
                thumbnail: true,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    // A network image keeps a loading animation running, so settling would
    // never finish; two frames carry the resolution through.
    await tester.pump();
    await tester.pump();
  }
}

void main() {
  testWidgets('a notFound resolution orphans the row', (tester) async {
    final repository = CapturingMediaRepository();

    await _pump(
      tester,
      data: const UnavailableData(kind: UnavailableKind.notFound),
      repository: repository,
    );

    expect(repository.writes, [(id: 'x', isOrphaned: true)]);
  });

  testWidgets('a successful resolution clears a stale orphan flag', (
    tester,
  ) async {
    final repository = CapturingMediaRepository();

    await _pump(
      tester,
      data: BytesData(bytes: _png, servedFrom: ServedFrom.platformGallery),
      repository: repository,
      isOrphaned: true,
    );

    expect(repository.writes, [(id: 'x', isOrphaned: false)]);
  });

  testWidgets('a network resolution leaves an orphan flag alone', (
    tester,
  ) async {
    // NetworkData only names a URL; nothing was fetched, so it is no
    // evidence that a subscription entry the poll marked missing is back.
    final repository = CapturingMediaRepository();

    await _pump(
      tester,
      data: NetworkData(
        url: Uri.parse('https://example.invalid/photo1.jpg'),
        servedFrom: ServedFrom.networkUrl,
      ),
      repository: repository,
      isOrphaned: true,
      settle: false,
    );

    // The resolution finished and reached the network image, so a
    // reconcile, had there been one, has already run.
    expect(find.byType(CachedNetworkImage), findsOneWidget);
    expect(repository.writes, isEmpty);
  });

  testWidgets('a healthy row that resolves writes nothing', (tester) async {
    // The steady state. Every MediaRepository write calls markRecordPending,
    // so a write here would queue one pending sync row per thumbnail that
    // scrolled into view.
    final repository = CapturingMediaRepository();

    await _pump(
      tester,
      data: BytesData(bytes: _png, servedFrom: ServedFrom.platformGallery),
      repository: repository,
    );

    expect(repository.writes, isEmpty);
  });

  // A revoked photo permission makes EVERY gallery tile fail at once, so a
  // write on this path would orphan a whole library and sync the claim.
  testWidgets('an accessDenied resolution never orphans', (tester) async {
    final repository = CapturingMediaRepository();

    await _pump(
      tester,
      data: const UnavailableData(kind: UnavailableKind.accessDenied),
      repository: repository,
    );

    expect(repository.writes, isEmpty);
  });

  // The availability work's own constraint: a fetch that outlived its time
  // budget must not permanently mark a diver's photo dead.
  testWidgets('a stillFetching resolution never orphans', (tester) async {
    final repository = CapturingMediaRepository();

    await _pump(
      tester,
      data: const UnavailableData(kind: UnavailableKind.stillFetching),
      repository: repository,
    );

    expect(repository.writes, isEmpty);
  });

  // The case where what reached the screen and what the ORIGIN reported
  // disagree. Reconciling from the final bytes would clear the flag here,
  // which is self-defeating: MediaStatus.cloudOnly requires isOrphaned, so
  // the cloud successfully covering for a dead origin would erase the very
  // state that makes cloudOnly render.
  testWidgets('a store fallback covering a dead origin still orphans', (
    tester,
  ) async {
    final repository = CapturingMediaRepository();

    await _pump(
      tester,
      data: const UnavailableData(kind: UnavailableKind.notFound),
      repository: repository,
      item: _storeBackedItem(),
      runtime: _runtimeServing(
        BytesData(bytes: _png, servedFrom: ServedFrom.storeNetwork),
      ),
    );

    expect(repository.writes, [(id: 'x', isOrphaned: true)]);
  });

  testWidgets('a store fallback that finds nothing still orphans', (
    tester,
  ) async {
    final repository = CapturingMediaRepository();

    await _pump(
      tester,
      data: const UnavailableData(kind: UnavailableKind.notFound),
      repository: repository,
      item: _storeBackedItem(),
      runtime: _runtimeServing(null),
    );

    expect(repository.writes, [(id: 'x', isOrphaned: true)]);
  });

  testWidgets('a store fallback does not orphan on an inconclusive origin', (
    tester,
  ) async {
    // accessDenied still means nothing was learned, whether or not the cloud
    // covered for it.
    final repository = CapturingMediaRepository();

    await _pump(
      tester,
      data: const UnavailableData(kind: UnavailableKind.accessDenied),
      repository: repository,
      item: _storeBackedItem(),
      runtime: _runtimeServing(
        BytesData(bytes: _png, servedFrom: ServedFrom.storeNetwork),
      ),
    );

    expect(repository.writes, isEmpty);
  });

  testWidgets('an already-orphaned row that stays missing writes nothing', (
    tester,
  ) async {
    final repository = CapturingMediaRepository();

    await _pump(
      tester,
      data: const UnavailableData(kind: UnavailableKind.notFound),
      repository: repository,
      isOrphaned: true,
    );

    expect(repository.writes, isEmpty);
  });

  testWidgets('a view-only browser writes down nothing it finds (issue '
      '#4165)', (tester) async {
    ViewOnlyMode.instance.debugActive = true;
    addTearDown(applyGlobalTestDefaults);
    final repository = CapturingMediaRepository();

    await _pump(
      tester,
      data: BytesData(bytes: _png, servedFrom: ServedFrom.platformGallery),
      repository: repository,
      isOrphaned: true,
    );

    expect(repository.writes, isEmpty);
  });
}
