import 'dart:async';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image/image.dart' as img;

import 'package:submersion/core/platform/browser_downloads.dart';
import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/services/media_store/media_object_store.dart';
import 'package:submersion/core/services/media_store/media_streaming.dart';
import 'package:submersion/core/services/media_store/store_keys.dart';
import 'package:submersion/features/demo_mode/data/demo_mode_gate.dart';
import 'package:submersion/features/media/data/resolvers/media_store_resolver.dart';
import 'package:submersion/features/media/data/services/asset_resolution_service.dart';
import 'package:submersion/features/media/domain/color/color_adjustment.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/presentation/helpers/browser_media_share.dart';
import 'package:submersion/features/media/presentation/helpers/media_share_helper.dart';
import 'package:submersion/features/media/presentation/providers/color_correction_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_bytes_providers.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/global_test_defaults.dart';

/// What the store holds for the item [id].
Uint8List _bytesOf(String id) =>
    Uint8List.fromList([4, 1, 6, 9, ...id.codeUnits]);

String _hash(String id) => sha256.convert(_bytesOf(id)).toString();

MediaItem _item(
  String id,
  String name, {
  MediaType type = MediaType.photo,
  MediaSourceType source = MediaSourceType.platformGallery,
  ColorAdjustment? adjustment,
}) => MediaItem(
  id: id,
  mediaType: type,
  sourceType: source,
  originalFilename: name,
  contentHash: _hash(id),
  colorAdjustment: adjustment,
  takenAt: DateTime.utc(2026),
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);

MediaItem _video(
  String id, {
  ColorAdjustment? adjustment,
  MediaSourceType source = MediaSourceType.platformGallery,
}) => _item(
  id,
  '$id.MP4',
  type: MediaType.video,
  adjustment: adjustment,
  source: source,
);

String _keyOf(MediaItem item) => StoreKeys.objectKey(
  item.contentHash!,
  extension: StoreKeys.extensionFor(item.originalFilename),
);

class _Store implements MediaObjectStore {
  _Store(List<MediaItem> held)
    : objects = {for (final i in held) _keyOf(i): _bytesOf(i.id)};

  final Map<String, Uint8List> objects;
  final List<String> asked = [];

  @override
  Future<StoreObjectInfo?> head(String key) async {
    asked.add(key);
    return switch (objects[key]) {
      null => null,
      final bytes => StoreObjectInfo(
        key: key,
        sizeBytes: bytes.length,
        lastModified: DateTime.utc(2026),
      ),
    };
  }

  @override
  Future<Uint8List> getBytes(String key) async => objects[key]!;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Like S3: a link of its own names the file.
class _LinkStore extends _Store implements NamedLinkStore {
  _LinkStore(super.held);

  @override
  Future<Uri> namedLink(String key, {required String fileName}) async =>
      Uri.https('s3.test', '/$key', {'name': fileName});
}

/// Like Drive and WebDAV: read a range at a time.
class _RangeStore extends _Store implements RangeReadStore {
  _RangeStore(super.held, {this.reading});

  /// Held until completed, for a test that looks at the dialog.
  final Completer<void>? reading;

  @override
  Future<Uint8List> readRange(
    String key, {
    required int start,
    required int endInclusive,
  }) async {
    await reading?.future;
    return Uint8List.sublistView(objects[key]!, start, endInclusive + 1);
  }
}

class _Downloads implements BrowserDownloads {
  _Downloads({this.stageProblem, this.saveError});

  final BrowserDownloadProblem? stageProblem;
  final Object? saveError;
  final List<({String name, String mime, List<int> bytes})> saved = [];
  final List<Uri> links = [];
  int discards = 0;

  @override
  Future<void> saveBytes(
    Uint8List bytes, {
    required String fileName,
    required String mimeType,
  }) async {
    saved.add((name: fileName, mime: mimeType, bytes: bytes));
  }

  @override
  Future<void> followLink(Uri url) async => links.add(url);

  @override
  Future<StagedDownload> stage({required int sizeBytes}) async {
    if (stageProblem case final problem?) {
      throw BrowserDownloadException(problem);
    }
    return _Staged(this);
  }

  @override
  Future<void> sweep() async {}
}

class _Staged implements StagedDownload {
  _Staged(this.downloads);

  final _Downloads downloads;
  final List<int> bytes = [];

  @override
  Future<void> add(Uint8List piece) async => bytes.addAll(piece);

  @override
  Future<void> save({
    required String fileName,
    required String mimeType,
  }) async {
    if (downloads.saveError case final error?) throw error;
    downloads.saved.add((name: fileName, mime: mimeType, bytes: bytes));
  }

  @override
  Future<void> discard() async => downloads.discards++;
}

class _NoResolver implements MediaStoreResolver {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A colour change that needs nothing measured from the pixels.
const _warmer = ColorAdjustment(warmth: 1);

final _reef = Uint8List.fromList(
  img.encodeJpg(
    img.Image(width: 8, height: 8)..clear(img.ColorRgb8(20, 100, 160)),
  ),
);

/// Sharing media from a browser (issue #4169).
void main() {
  late _Downloads downloads;
  late List<bool> results;
  late GoRouter router;

  /// A new value builds the button that shares afresh, as crossing a width
  /// breakpoint does to the media library.
  late ValueNotifier<int> layout;
  setUp(() {
    layout = ValueNotifier(0);
    addTearDown(layout.dispose);
    downloads = _Downloads();
    results = [];
  });

  Future<void> share(
    WidgetTester tester,
    List<MediaItem> items, {
    required MediaObjectStore? store,
    Map<String, Uint8List> shown = const {},
    Map<String, Uint8List> originals = const {},
    Object? storeError,
    bool browser = true,
  }) async {
    router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            body: ValueListenableBuilder(
              valueListenable: layout,
              builder: (_, value, _) => Consumer(
                key: ValueKey(value),
                builder: (context, ref, _) => TextButton(
                  onPressed: () async =>
                      results.add(await shareMediaItems(context, ref, items)),
                  child: const Text('SHARE'),
                ),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/before',
          builder: (_, _) => const Scaffold(body: Text('BEFORE')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          if (browser)
            deviceCapabilitiesProvider.overrideWithValue(
              DeviceCapabilities.web,
            ),
          browserDownloadsProvider.overrideWithValue(downloads),
          diverAutoColorCorrectionProvider.overrideWithValue(false),
          mediaStoreRuntimeProvider.overrideWith(
            (ref) async => storeError != null
                ? throw storeError
                : store == null
                ? null
                : MediaStoreRuntime(
                    storeId: 's',
                    store: store,
                    resolver: _NoResolver(),
                  ),
          ),
          mediaBytesProvider.overrideWith(
            (ref, item) async => ResolvedAssetResult(
              bytes: shown[item.id],
              status: shown.containsKey(item.id)
                  ? ResolutionStatus.resolved
                  : ResolutionStatus.unavailable,
            ),
          ),
          mediaOriginalOnlyBytesProvider.overrideWith(
            (ref, item) async => ResolvedAssetResult(
              bytes: originals[item.id],
              status: originals.containsKey(item.id)
                  ? ResolutionStatus.resolved
                  : ResolutionStatus.unavailable,
            ),
          ),
        ],
        // The app's own router: a browser's Back swaps its pages.
        child: MaterialApp.router(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.tap(find.text('SHARE'));
    await tester.pump();
  }

  testWidgets('a photo saves its stored original', (tester) async {
    final photo = _item('p1', 'IMG_1.HEIC');
    await share(tester, [photo], store: _Store([photo]));
    await tester.pumpAndSettle();
    expect(downloads.saved.single.name, 'IMG_1.HEIC');
    expect(downloads.saved.single.mime, 'image/heic');
    expect(downloads.saved.single.bytes, _bytesOf('p1'));
    expect(results, [true]);
    expect(find.byType(SnackBar), findsNothing);
    // The dialog is gone, and the page it was opened from is not.
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('SHARE'), findsOneWidget);
  });

  testWidgets('a corrected photo saves a corrected JPEG', (tester) async {
    final photo = _item('p1', 'IMG_1.HEIC', adjustment: _warmer);
    await share(tester, [photo], store: _Store([photo]), shown: {'p1': _reef});
    // The codec and the isolate that encodes run in real time.
    for (var i = 0; i < 100 && results.isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
    expect(downloads.saved.single.name, 'IMG_1.jpg');
    expect(downloads.saved.single.mime, 'image/jpeg');
    final pixel = img
        .decodeJpg(Uint8List.fromList(downloads.saved.single.bytes))!
        .getPixel(4, 4);
    // 20 in the photo.
    expect(pixel.r, greaterThan(22));
  });

  testWidgets('a correction that fails saves the original', (tester) async {
    final photo = _item('p1', 'reef.jpg', adjustment: _warmer);
    await share(
      tester,
      [photo],
      store: _Store([photo]),
      shown: {
        'p1': Uint8List.fromList([1, 2, 3]),
      },
    );
    for (var i = 0; i < 100 && results.isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
    expect(downloads.saved.single.name, 'reef.jpg');
    expect(downloads.saved.single.bytes, _bytesOf('p1'));
  });

  testWidgets('a document saves its original', (tester) async {
    final document = _item('d1', 'card.pdf', type: MediaType.document);
    await share(tester, [document], store: _Store([document]));
    await tester.pumpAndSettle();
    expect(downloads.saved.single.name, 'card.pdf');
    expect(downloads.saved.single.mime, 'application/pdf');
  });

  testWidgets('a photo in no store saves what the page can show', (
    tester,
  ) async {
    final photo = _item(
      'p1',
      'IMG_1.HEIC',
      source: MediaSourceType.serviceConnector,
    );
    await share(tester, [photo], store: null, shown: {'p1': _reef});
    await tester.pumpAndSettle();
    // Named for the JPEG it is, not the HEIC the server keeps.
    expect(downloads.saved.single.name, 'IMG_1.jpg');
    expect(downloads.saved.single.bytes, _reef);
  });

  testWidgets("a photo service's original is saved over the page's copy", (
    tester,
  ) async {
    final photo = _item(
      'p1',
      'IMG_1.jpg',
      source: MediaSourceType.serviceConnector,
    );
    final original = Uint8List.fromList([..._reef, 0]);
    await share(
      tester,
      [photo],
      store: null,
      shown: {'p1': _reef},
      originals: {'p1': original},
    );
    await tester.pumpAndSettle();
    expect(downloads.saved.single.bytes, original);
  });

  testWidgets("a photo service's photo is corrected from its original", (
    tester,
  ) async {
    final photo = _item(
      'p1',
      'IMG_1.jpg',
      source: MediaSourceType.serviceConnector,
      adjustment: _warmer,
    );
    final larger = Uint8List.fromList(
      img.encodeJpg(
        img.Image(width: 16, height: 16)..clear(img.ColorRgb8(20, 100, 160)),
      ),
    );
    await share(
      tester,
      [photo],
      store: null,
      shown: {'p1': _reef},
      originals: {'p1': larger},
    );
    for (var i = 0; i < 100 && results.isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
    final saved = img.decodeJpg(
      Uint8List.fromList(downloads.saved.single.bytes),
    )!;
    expect(saved.width, 16);
    expect(saved.getPixel(8, 8).r, greaterThan(22));
  });

  testWidgets('a store that will not open says so and closes the dialog', (
    tester,
  ) async {
    await share(
      tester,
      [_item('p1', 'a.jpg')],
      store: null,
      storeError: StateError('locked'),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Failed to share'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('SHARE'), findsOneWidget);
    expect(downloads.saved, isEmpty);
    expect(results, [false]);
  });

  testWidgets('an S3 video follows its named link, with no video dialog', (
    tester,
  ) async {
    final video = _video('GOPR0012');
    await share(tester, [video], store: _LinkStore([video]));
    expect(find.text('Preparing video'), findsNothing);
    await tester.pumpAndSettle();
    expect(downloads.links.single.host, 's3.test');
    expect(downloads.links.single.queryParameters['name'], 'GOPR0012.MP4');
    expect(downloads.saved, isEmpty);
    expect(results, [true]);
  });

  testWidgets('a Drive video shows its progress, then saves', (tester) async {
    final video = _video('GOPR0012');
    final reading = Completer<void>();
    await share(tester, [video], store: _RangeStore([video], reading: reading));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Preparing video'), findsOneWidget);
    expect(downloads.saved, isEmpty);
    reading.complete();
    await tester.pumpAndSettle();
    expect(find.text('Preparing video'), findsNothing);
    expect(downloads.saved.single.name, 'GOPR0012.MP4');
    expect(downloads.saved.single.mime, 'video/mp4');
    expect(downloads.saved.single.bytes, _bytesOf('GOPR0012'));
    expect(results, [true]);
  });

  testWidgets('Cancel saves nothing and is no error', (tester) async {
    final video = _video('GOPR0012');
    await share(tester, [
      video,
      _item('p1', 'a.jpg'),
    ], store: _RangeStore([video], reading: Completer<void>()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(downloads.saved, isEmpty);
    expect(downloads.discards, 1);
    expect(results, [false]);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('SHARE'), findsOneWidget);
  });

  testWidgets("the browser's Back stops the download", (tester) async {
    final video = _video('GOPR0012');
    final reading = Completer<void>();
    await share(tester, [video], store: _RangeStore([video], reading: reading));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    router.go('/before');
    await tester.pumpAndSettle();
    expect(find.text('BEFORE'), findsOneWidget);
    expect(find.text('Preparing video'), findsNothing);
    reading.complete();
    await tester.pumpAndSettle();
    expect(downloads.saved, isEmpty);
    expect(downloads.discards, 1);
    expect(results, [false]);
  });

  testWidgets('a resize that rebuilds the page leaves nothing out', (
    tester,
  ) async {
    final video = _video('GOPR0012');
    final photo = _item('p1', 'a.jpg');
    final reading = Completer<void>();
    await share(tester, [
      video,
      photo,
    ], store: _RangeStore([video, photo], reading: reading));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    layout.value++;
    await tester.pump();
    reading.complete();
    await tester.pumpAndSettle();
    expect(downloads.saved.map((s) => s.name), ['GOPR0012.MP4', 'a.jpg']);
    expect(find.byType(SnackBar), findsNothing);
    expect(results, [true]);
  });

  testWidgets('a damaged original is not handed over', (tester) async {
    final photo = _item('p1', 'a.jpg');
    final store = _Store([photo]);
    store.objects[_keyOf(photo)] = Uint8List.sublistView(_bytesOf('p1'), 0, 3);
    await share(tester, [photo], store: store);
    await tester.pumpAndSettle();
    expect(downloads.saved, isEmpty);
    expect(find.textContaining('Failed to share'), findsOneWidget);
    expect(results, [false]);
  });

  testWidgets('a video that cannot be saved leaves no staged file', (
    tester,
  ) async {
    downloads = _Downloads(saveError: StateError('no'));
    final video = _video('v1');
    await share(tester, [video], store: _RangeStore([video]));
    await tester.pumpAndSettle();
    expect(downloads.discards, 1);
    expect(find.textContaining('Failed to share'), findsOneWidget);
    expect(results, [false]);
  });

  testWidgets('a corrected video asks before anything is fetched', (
    tester,
  ) async {
    final video = _video('v1', adjustment: _warmer);
    final store = _LinkStore([video]);
    await share(tester, [video], store: store);
    await tester.pumpAndSettle();
    expect(find.text("Couldn't apply the color correction"), findsOneWidget);
    expect(store.asked, isEmpty);
    await tester.tap(find.text('Share original'));
    await tester.pumpAndSettle();
    expect(downloads.links, hasLength(1));
  });

  testWidgets('declining the original downloads nothing at all', (
    tester,
  ) async {
    final video = _video('v1', adjustment: _warmer);
    final photo = _item('p1', 'a.jpg');
    final store = _LinkStore([video, photo]);
    await share(tester, [photo, video], store: store);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(store.asked, isEmpty);
    expect(downloads.saved, isEmpty);
    expect(results, [false]);
  });

  testWidgets('one missing of three is counted as skipped', (tester) async {
    final photos = [for (final n in '123'.split('')) _item(n, 'p$n.jpg')];
    await share(tester, photos, store: _Store([photos[0], photos[2]]));
    await tester.pumpAndSettle();
    expect(downloads.saved.map((s) => s.name), ['p1.jpg', 'p3.jpg']);
    expect(find.text('Exported: 2. Skipped: 1.'), findsOneWidget);
    expect(results, [true]);
  });

  for (final (problem, message) in [
    (
      BrowserDownloadProblem.noStorage,
      "This browser window can't store a video while it downloads. "
          'Try a normal (non-private) window.',
    ),
    (
      BrowserDownloadProblem.noRoom,
      "There isn't enough free browser storage to download this video.",
    ),
  ]) {
    testWidgets('${problem.name} says what to do', (tester) async {
      downloads = _Downloads(stageProblem: problem);
      final video = _video('v1');
      await share(tester, [video], store: _RangeStore([video]));
      await tester.pumpAndSettle();
      expect(find.text(message), findsOneWidget);
      expect(results, [false]);
    });
  }

  testWidgets('a photo that is only on another device cannot be shared', (
    tester,
  ) async {
    await share(tester, [_item('p1', 'a.jpg')], store: _Store([]));
    await tester.pumpAndSettle();
    expect(find.text('Cannot share this photo'), findsOneWidget);
    expect(results, [false]);
  });

  testWidgets("a photo service's video never goes out as its poster", (
    tester,
  ) async {
    final video = _video('v1', source: MediaSourceType.serviceConnector);
    await share(tester, [video], store: null, shown: {'v1': _reef});
    await tester.pumpAndSettle();
    expect(downloads.saved, isEmpty);
    expect(find.text('Cannot share this photo'), findsOneWidget);
  });

  testWidgets('demo mode refuses it', (tester) async {
    addTearDown(applyGlobalTestDefaults);
    DemoModeGate.instance.markActive(true);
    final photo = _item('p1', 'a.jpg');
    final store = _Store([photo]);
    await share(tester, [photo], store: store);
    await tester.pumpAndSettle();
    expect(store.asked, isEmpty);
    expect(downloads.saved, isEmpty);
    expect(results, [false]);
  });

  testWidgets('an installed app never comes here', (tester) async {
    final photo = _video('v1', source: MediaSourceType.serviceConnector);
    final store = _Store([photo]);
    await share(tester, [photo], store: store, browser: false);
    await tester.pump(const Duration(milliseconds: 100));
    expect(store.asked, isEmpty);
    expect(downloads.saved, isEmpty);
  });
}
