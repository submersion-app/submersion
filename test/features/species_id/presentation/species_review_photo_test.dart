import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/presentation/widgets/media_item_view.dart';
import 'package:submersion/features/species_id/data/repositories/media_identification_repository.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/species_review.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_review_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/species_review_photo.dart';
import 'package:submersion/features/species_id/presentation/widgets/suggested_species_section.dart';

import '../../media/presentation/support/media_widget_harness.dart';
import '../data/identification_fixtures.dart';

/// Serves [forMedia] from a fixed list, reading nothing else.
class _Identifications implements MediaIdentificationRepository {
  _Identifications(this.rows);

  final List<MediaIdentification> rows;

  @override
  Future<List<MediaIdentification>> forMedia(String mediaId) async => [
    for (final r in rows)
      if (r.mediaId == mediaId) r,
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The large photo Species to review previews (issue #5340).
void main() {
  group('reviewBoxProvider', () {
    ProviderContainer container() {
      final c = ProviderContainer(
        overrides: [
          mediaIdentificationRepositoryProvider.overrideWithValue(
            _Identifications([identification('i1', mediaId: 'm1')]),
          ),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('returns the identification\'s box', () async {
      final box = await container().read(
        reviewBoxProvider(('m1', 'i1')).future,
      );
      expect(box, identification('i1').box);
    });

    test('is null for an id the media does not hold', () async {
      final box = await container().read(
        reviewBoxProvider(('m1', 'other')).future,
      );
      expect(box, isNull);
    });
  });

  group('SpeciesReviewPhoto', () {
    const boxKey = ValueKey('species_review_box');

    Future<void> pump(
      WidgetTester tester,
      ReviewItem item, {
      IdentificationBox? box,
      Size? imageSize,
      MediaSourceData? resolverData,
      Future<IdentificationBox?>? pendingBox,
    }) async {
      await tester.pumpWidget(
        await mediaTestApp(
          resolverData: resolverData,
          overrides: [
            reviewBoxProvider.overrideWith(
              (ref, key) => pendingBox ?? Future.value(box),
            ),
          ],
          home: Center(
            child: SizedBox(
              width: 400,
              height: 300,
              child: SpeciesReviewPhoto(item: item, debugImageSize: imageSize),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('a video shows its crop large, with no box', (tester) async {
      await pump(
        tester,
        ReviewItem(
          media: testMediaItem(id: 'v1', mediaType: MediaType.video),
          cropIdentificationId: 'i1',
        ),
        box: const IdentificationBox(x: .25, y: .25, width: .5, height: .5),
        imageSize: const Size(800, 600),
      );
      expect(find.byType(IdentificationCrop), findsOneWidget);
      expect(find.byKey(boxKey), findsNothing);
    });

    testWidgets('an item with no crop and no box shows the photo', (
      tester,
    ) async {
      await pump(tester, ReviewItem(media: testMediaItem(id: 'm1')));
      expect(find.byType(MediaItemView), findsOneWidget);
      expect(find.byKey(boxKey), findsNothing);
    });

    testWidgets('a photo with a box draws it once its size is known', (
      tester,
    ) async {
      await pump(
        tester,
        ReviewItem(
          media: testMediaItem(id: 'm1'),
          cropIdentificationId: 'i1',
        ),
        box: const IdentificationBox(x: .25, y: .25, width: .5, height: .5),
        imageSize: const Size(800, 600),
      );
      expect(find.byType(MediaItemView), findsOneWidget);
      final origin = tester.getTopLeft(find.byType(SpeciesReviewPhoto));
      expect(
        tester.getRect(find.byKey(boxKey)).shift(-origin),
        const Rect.fromLTWH(100, 75, 200, 150),
      );
    });

    testWidgets('the box carries a halo, so it shows over dark water too', (
      tester,
    ) async {
      await pump(
        tester,
        ReviewItem(
          media: testMediaItem(id: 'm1'),
          cropIdentificationId: 'i1',
        ),
        box: const IdentificationBox(x: .25, y: .25, width: .5, height: .5),
        imageSize: const Size(800, 600),
      );
      final scheme = Theme.of(tester.element(find.byKey(boxKey))).colorScheme;
      final borders = [
        for (final box in tester.widgetList<DecoratedBox>(
          find.descendant(
            of: find.byKey(boxKey),
            matching: find.byType(DecoratedBox),
            matchRoot: true,
          ),
        ))
          ((box.decoration as BoxDecoration).border! as Border).top.color,
      ];
      expect(borders, [scheme.surface, scheme.primary]);
    });

    testWidgets('a photo whose box is unknown shows its crop large', (
      tester,
    ) async {
      await pump(
        tester,
        ReviewItem(
          media: testMediaItem(id: 'm1'),
          cropIdentificationId: 'i1',
        ),
        imageSize: const Size(800, 600),
      );
      expect(find.byType(IdentificationCrop), findsOneWidget);
      expect(find.byKey(boxKey), findsNothing);
    });

    testWidgets('a photo not on this device shows its crop, box or not', (
      tester,
    ) async {
      await pump(
        tester,
        ReviewItem(
          media: testMediaItem(id: 'm1'),
          cropIdentificationId: 'i1',
        ),
        box: const IdentificationBox(x: .25, y: .25, width: .5, height: .5),
        resolverData: const UnavailableData(kind: UnavailableKind.notFound),
      );
      expect(find.byType(IdentificationCrop), findsOneWidget);
      expect(find.byKey(boxKey), findsNothing);
    });

    testWidgets('the photo stays put when its box arrives', (tester) async {
      final box = Completer<IdentificationBox?>();
      await pump(
        tester,
        ReviewItem(
          media: testMediaItem(id: 'm1'),
          cropIdentificationId: 'i1',
        ),
        pendingBox: box.future,
        imageSize: const Size(800, 600),
      );
      final before = tester.state(find.byType(MediaItemView));
      box.complete(
        const IdentificationBox(x: .25, y: .25, width: .5, height: .5),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(boxKey), findsOneWidget);
      expect(tester.state(find.byType(MediaItemView)), same(before));
    });

    testWidgets('the box follows the decoded photo, and a new photo is '
        'measured afresh', (tester) async {
      const box = IdentificationBox(x: .25, y: .25, width: .5, height: .5);
      Future<void> decode() async {
        for (var i = 0; i < 20; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump();
          if (find.byKey(boxKey).evaluate().isNotEmpty) return;
        }
      }

      Widget photo(String id) => Center(
        child: SizedBox(
          width: 400,
          height: 300,
          child: SpeciesReviewPhoto(
            item: ReviewItem(
              media: testMediaItem(id: id),
              cropIdentificationId: 'i1',
            ),
          ),
        ),
      );
      final app = await mediaTestApp(
        overrides: [reviewBoxProvider.overrideWith((ref, key) async => box)],
        home: const SizedBox(),
      );
      Widget withHome(Widget home) => (app as ProviderScope).copyWithHome(home);
      await tester.pumpWidget(withHome(photo('m1')));
      await decode();
      // The harness serves a 1 x 1 photo: drawn as a 300 x 300 square.
      final origin = tester.getTopLeft(find.byType(SpeciesReviewPhoto));
      expect(
        tester.getRect(find.byKey(boxKey)).shift(-origin),
        const Rect.fromLTWH(125, 75, 150, 150),
      );
      await tester.pumpWidget(withHome(photo('m2')));
      expect(find.byKey(boxKey), findsNothing);
      await decode();
      expect(find.byKey(boxKey), findsOneWidget);
    });
  });
}

extension on ProviderScope {
  /// The same scope and app with [home] in place of its home.
  ProviderScope copyWithHome(Widget home) {
    final app = child as MaterialApp;
    return ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        locale: app.locale,
        localizationsDelegates: app.localizationsDelegates,
        supportedLocales: app.supportedLocales,
        home: home,
      ),
    );
  }
}
