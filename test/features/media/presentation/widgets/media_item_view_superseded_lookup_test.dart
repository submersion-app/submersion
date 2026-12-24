import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/media/data/services/media_source_resolver_registry.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/services/media_source_resolver.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/domain/value_objects/verify_result.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/media/presentation/widgets/media_item_view.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Answers each source only when the test says so, and counts how often each
/// was asked for.
class _HeldResolver implements MediaSourceResolver {
  final _answers = <String, Completer<MediaSourceData>>{};
  final calls = <String, int>{};

  Completer<MediaSourceData> _of(String asset) =>
      _answers.putIfAbsent(asset, Completer<MediaSourceData>.new);

  void answer(String asset, MediaSourceData data) => _of(asset).complete(data);

  @override
  MediaSourceType get sourceType => MediaSourceType.platformGallery;
  @override
  bool canResolveOnThisDevice(MediaItem item) => true;
  @override
  Future<MediaSourceData> resolve(MediaItem item) {
    final asset = item.platformAssetId!;
    calls[asset] = (calls[asset] ?? 0) + 1;
    return _of(asset).future;
  }

  @override
  Future<MediaSourceData> resolveThumbnail(
    MediaItem item, {
    required Size target,
  }) => resolve(item);
  @override
  Future<VerifyResult> verify(MediaItem item) async => VerifyResult.available;
}

/// The one photo, its picture held in [asset].
MediaItem _photo(String asset) => MediaItem(
  id: 'photo',
  mediaType: MediaType.photo,
  sourceType: MediaSourceType.platformGallery,
  platformAssetId: asset,
  takenAt: DateTime(2024),
  createdAt: DateTime(2024),
  updatedAt: DateTime(2024),
);

const _missing = UnavailableData(kind: UnavailableKind.notFound);
const _slow = UnavailableData(kind: UnavailableKind.stillFetching);

/// A sync can point a photo at another source and keep its id. What the
/// first source answers after that says nothing about the photo on screen.
void main() {
  late _HeldResolver resolver;
  late ValueNotifier<String> asset;
  late int failures;

  setUp(() {
    resolver = _HeldResolver();
    asset = ValueNotifier('old');
    failures = 0;
  });
  tearDown(() => asset.dispose());

  Widget app() => ProviderScope(
    overrides: [
      mediaSourceResolverRegistryProvider.overrideWithValue(
        MediaSourceResolverRegistry({resolver.sourceType: resolver}),
      ),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: ValueListenableBuilder<String>(
        valueListenable: asset,
        builder: (context, asset, _) => MediaItemView(
          item: _photo(asset),
          thumbnail: true,
          recordsMissing: false,
          waitsForSlowFetch: true,
          onImageFailed: () => failures++,
        ),
      ),
    ),
  );

  // Real time as well as frames: images decode outside the fake clock.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
  }

  final picture = BytesData(
    bytes: img.encodePng(img.Image(width: 4, height: 4)),
  );
  final corrupt = BytesData(bytes: Uint8List.fromList([1, 2, 3, 4, 5]));

  testWidgets('a source found missing after its replacement drew is not a '
      'failure', (tester) async {
    await tester.pumpWidget(app());
    await settle(tester);
    asset.value = 'new';
    await settle(tester);
    resolver.answer('new', picture);
    await settle(tester);
    expect(find.byType(Image), findsOneWidget);

    resolver.answer('old', _missing);
    await settle(tester);
    expect(failures, 0);
    expect(find.byType(Image), findsOneWidget);
  });

  testWidgets('a source still downloading after its replacement drew is not '
      'waited for', (tester) async {
    await tester.pumpWidget(app());
    await settle(tester);
    asset.value = 'new';
    await settle(tester);
    resolver.answer('new', picture);
    await settle(tester);

    resolver.answer('old', _slow);
    await settle(tester);
    await tester.pump(MediaItemView.slowFetchRetryDelay);
    await settle(tester);
    expect(resolver.calls, {'old': 1, 'new': 1});
  });

  testWidgets('a source found missing just as it is replaced is not a '
      'failure', (tester) async {
    await tester.pumpWidget(app());
    await settle(tester);
    // Answered, its report waiting for the next frame, which replaces it.
    resolver.answer('old', _missing);
    await tester.idle();
    asset.value = 'new';
    await settle(tester);
    expect(failures, 0);

    // The replacement's own failure is still heard.
    resolver.answer('new', _missing);
    await settle(tester);
    expect(failures, 1);
  });

  testWidgets('a picture that does not decode is not a failure once its '
      'source is replaced', (tester) async {
    await tester.pumpWidget(app());
    await settle(tester);
    resolver.answer('old', corrupt);
    await tester.idle();
    // Drawn, so its decode has begun, then replaced before that ends.
    await tester.pump();
    asset.value = 'new';
    await tester.pump();
    await settle(tester);
    tester.takeException();
    expect(failures, 0);

    resolver.answer('new', picture);
    await settle(tester);
    expect(failures, 0);
    expect(find.byType(Image), findsOneWidget);
  });
}
