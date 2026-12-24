import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/data/services/media_source_resolver_registry.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/services/media_source_resolver.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/domain/value_objects/verify_result.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/media/presentation/widgets/media_item_view.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

class _StubResolver implements MediaSourceResolver {
  _StubResolver(this._data, this.sourceType);
  final MediaSourceData _data;
  @override
  final MediaSourceType sourceType;
  int resolveCalls = 0;
  @override
  bool canResolveOnThisDevice(MediaItem item) => true;
  @override
  Future<MediaSourceData> resolve(MediaItem item) async {
    resolveCalls++;
    return _data;
  }

  @override
  Future<MediaSourceData> resolveThumbnail(
    MediaItem item, {
    required Size target,
  }) => resolve(item);
  @override
  Future<VerifyResult> verify(MediaItem item) async => VerifyResult.available;
}

class _ThrowingResolver implements MediaSourceResolver {
  @override
  MediaSourceType get sourceType => MediaSourceType.platformGallery;
  @override
  bool canResolveOnThisDevice(MediaItem item) => true;
  @override
  Future<MediaSourceData> resolve(MediaItem item) async {
    throw StateError('boom');
  }

  @override
  Future<MediaSourceData> resolveThumbnail(
    MediaItem item, {
    required Size target,
  }) => resolve(item);
  @override
  Future<VerifyResult> verify(MediaItem item) async => VerifyResult.available;
}

MediaItem _item({String id = 'x'}) => MediaItem(
  id: id,
  mediaType: MediaType.photo,
  sourceType: MediaSourceType.platformGallery,
  takenAt: DateTime.utc(2024, 1, 1),
  createdAt: DateTime.utc(2024, 1, 1),
  updatedAt: DateTime.utc(2024, 1, 1),
);

Widget _wrap({required Widget child, required MediaSourceResolver resolver}) {
  return ProviderScope(
    overrides: [
      mediaSourceResolverRegistryProvider.overrideWithValue(
        MediaSourceResolverRegistry({resolver.sourceType: resolver}),
      ),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: child),
    ),
  );
}

// Minimal valid 1x1 transparent PNG so Image.memory can decode it.
final _pngBytes = Uint8List.fromList([
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x48,
  0x44,
  0x52,
  0x00,
  0x00,
  0x00,
  0x01,
  0x00,
  0x00,
  0x00,
  0x01,
  0x08,
  0x06,
  0x00,
  0x00,
  0x00,
  0x1F,
  0x15,
  0xC4,
  0x89,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x44,
  0x41,
  0x54,
  0x78,
  0x9C,
  0x63,
  0xFA,
  0xFF,
  0x1F,
  0x00,
  0x01,
  0xAD,
  0x4F,
  0x41,
  0x9F,
  0x00,
  0x00,
  0x00,
  0x00,
  0x49,
  0x45,
  0x4E,
  0x44,
  0xAE,
  0x42,
  0x60,
  0x82,
]);

MediaItem _videoItem({String id = 'v'}) => MediaItem(
  id: id,
  mediaType: MediaType.video,
  sourceType: MediaSourceType.localFile,
  takenAt: DateTime.utc(2024, 1, 1),
  createdAt: DateTime.utc(2024, 1, 1),
  updatedAt: DateTime.utc(2024, 1, 1),
);

void main() {
  testWidgets('renders a video placeholder for a video FileData', (
    tester,
  ) async {
    // A local video resolves to the raw video file, which Image.file cannot
    // decode ("Invalid image data"). The view must show a video placeholder
    // instead of feeding the file to Image.file.
    final stub = _StubResolver(
      FileData(file: File('/tmp/no-such-clip.mp4')),
      MediaSourceType.localFile,
    );
    await tester.pumpWidget(
      _wrap(
        child: MediaItemView(item: _videoItem()),
        resolver: stub,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.movie_outlined), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('renders Image.memory for BytesData', (tester) async {
    final stub = _StubResolver(
      BytesData(bytes: _pngBytes),
      MediaSourceType.platformGallery,
    );
    await tester.pumpWidget(
      _wrap(
        child: MediaItemView(item: _item()),
        resolver: stub,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsOneWidget);
  });

  testWidgets('renders UnavailableMediaPlaceholder for UnavailableData', (
    tester,
  ) async {
    final stub = _StubResolver(
      const UnavailableData(kind: UnavailableKind.notFound),
      MediaSourceType.platformGallery,
    );
    await tester.pumpWidget(
      _wrap(
        child: MediaItemView(item: _item()),
        resolver: stub,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('File not found'), findsOneWidget);
  });

  testWidgets(
    'renders UnavailableMediaPlaceholder when resolver future throws',
    (tester) async {
      final resolver = _ThrowingResolver();
      await tester.pumpWidget(
        _wrap(
          child: MediaItemView(item: _item()),
          resolver: resolver,
        ),
      );
      await tester.pumpAndSettle();
      // notFound is the generic "we couldn't load this" fallback the widget
      // uses for any thrown resolver error — i.e. NOT a permanent shimmer.
      expect(find.text('File not found'), findsOneWidget);
    },
  );

  testWidgets('memoizes future across rebuilds with the same item', (
    tester,
  ) async {
    final stub = _StubResolver(
      BytesData(bytes: _pngBytes),
      MediaSourceType.platformGallery,
    );
    final key = UniqueKey();
    Widget treeWith(String label) => _wrap(
      child: Column(
        children: [
          Text(label),
          SizedBox(
            width: 50,
            height: 50,
            child: MediaItemView(key: key, item: _item()),
          ),
        ],
      ),
      resolver: stub,
    );

    await tester.pumpWidget(treeWith('first'));
    await tester.pumpAndSettle();
    expect(stub.resolveCalls, 1);

    // Force a rebuild by changing a sibling. Same MediaItem identity, same
    // widget key — the memoized future should NOT be recomputed.
    await tester.pumpWidget(treeWith('second'));
    await tester.pumpAndSettle();
    expect(stub.resolveCalls, 1);
  });

  testWidgets(
    'gracefully handles a registry that has no resolver for the item sourceType',
    (tester) async {
      // Registry registered ONLY for signature; the item's sourceType is
      // platformGallery — `resolverFor` will throw UnsupportedError
      // synchronously in `_resolve()`. Because `_resolve()` is `async`, the
      // throw becomes a Future error and FutureBuilder.hasError renders the
      // UnavailableMediaPlaceholder instead of crashing initState.
      final unrelated = _StubResolver(
        const UnavailableData(kind: UnavailableKind.notFound),
        MediaSourceType.signature,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            mediaSourceResolverRegistryProvider.overrideWithValue(
              MediaSourceResolverRegistry({
                MediaSourceType.signature: unrelated,
              }),
            ),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: MediaItemView(item: _item())),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('File not found'), findsOneWidget);
    },
  );

  testWidgets(
    'recomputes future when a pointer field changes in-place (same id)',
    (tester) async {
      // Same id, but platformAssetId changes — this is the in-place
      // mutation case where `_inputsChanged` previously returned false
      // because only id+sourceType were checked, leaving stale resolved
      // bytes on screen. Equatable-based comparison fixes it.
      final stub = _StubResolver(
        BytesData(bytes: _pngBytes),
        MediaSourceType.platformGallery,
      );
      final key = UniqueKey();
      MediaItem itemWithAssetId(String assetId) => MediaItem(
        id: 'same-id',
        mediaType: MediaType.photo,
        sourceType: MediaSourceType.platformGallery,
        platformAssetId: assetId,
        takenAt: DateTime.utc(2024, 1, 1),
        createdAt: DateTime.utc(2024, 1, 1),
        updatedAt: DateTime.utc(2024, 1, 1),
      );
      Widget treeFor(MediaItem item) => _wrap(
        child: SizedBox(
          width: 50,
          height: 50,
          child: MediaItemView(key: key, item: item),
        ),
        resolver: stub,
      );

      await tester.pumpWidget(treeFor(itemWithAssetId('asset-A')));
      await tester.pumpAndSettle();
      expect(stub.resolveCalls, 1);

      await tester.pumpWidget(treeFor(itemWithAssetId('asset-B')));
      await tester.pumpAndSettle();
      expect(stub.resolveCalls, 2);
    },
  );

  testWidgets('recomputes future when item.id changes', (tester) async {
    final stub = _StubResolver(
      BytesData(bytes: _pngBytes),
      MediaSourceType.platformGallery,
    );
    final key = UniqueKey();
    Widget treeFor(String id) => _wrap(
      child: SizedBox(
        width: 50,
        height: 50,
        child: MediaItemView(
          key: key,
          item: _item(id: id),
        ),
      ),
      resolver: stub,
    );

    await tester.pumpWidget(treeFor('id-a'));
    await tester.pumpAndSettle();
    expect(stub.resolveCalls, 1);

    await tester.pumpWidget(treeFor('id-b'));
    await tester.pumpAndSettle();
    expect(stub.resolveCalls, 2);
  });

  group('a photo outside a limited selection', () {
    const limited = UnavailableData(
      kind: UnavailableKind.accessDenied,
      limitedAccess: true,
    );

    // The viewer shows the ways back; a grid tile has no room for them.
    testWidgets('the viewer offers full access and the selection', (
      tester,
    ) async {
      final resolver = _StubResolver(limited, MediaSourceType.platformGallery);
      await tester.pumpWidget(
        _wrap(
          resolver: resolver,
          child: MediaItemView(item: _item(), showAccessActions: true),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Allow full access'), findsOneWidget);
      expect(find.text('Choose photo again'), findsOneWidget);
    });

    testWidgets('they fit a small phone with large text', (tester) async {
      tester.view
        ..physicalSize = const Size(320, 568)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final resolver = _StubResolver(limited, MediaSourceType.platformGallery);
      await tester.pumpWidget(
        _wrap(
          resolver: resolver,
          child: MediaItemView(item: _item(), showAccessActions: true),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final message = tester.getRect(find.text('Not in your allowed photos'));
      final button = tester.getRect(find.text('Allow full access'));
      expect(button.top, greaterThan(message.bottom));
      expect(button.top - message.bottom, lessThan(60), reason: 'together');
    });

    testWidgets('a grid tile shows the placeholder alone', (tester) async {
      final resolver = _StubResolver(limited, MediaSourceType.platformGallery);
      await tester.pumpWidget(
        _wrap(
          resolver: resolver,
          child: MediaItemView(item: _item(), thumbnail: true),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Not in your allowed photos'), findsOneWidget);
      expect(find.text('Allow full access'), findsNothing);
    });

    testWidgets('plain denied access offers no actions', (tester) async {
      final resolver = _StubResolver(
        const UnavailableData(kind: UnavailableKind.accessDenied),
        MediaSourceType.platformGallery,
      );
      await tester.pumpWidget(
        _wrap(
          resolver: resolver,
          child: MediaItemView(item: _item(), showAccessActions: true),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Allow full access'), findsNothing);
    });
  });
}
