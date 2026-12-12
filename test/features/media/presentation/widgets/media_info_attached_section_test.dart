import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/documents/data/repositories/document_owner_options_repository.dart';
import 'package:submersion/features/documents/domain/entities/document.dart';
import 'package:submersion/features/documents/presentation/providers/document_owner_providers.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/entities/photo_record.dart';
import 'package:submersion/features/media/domain/value_objects/media_owner_edits.dart';
import 'package:submersion/features/media/domain/value_objects/media_owners.dart';
import 'package:submersion/features/media/presentation/editing/photo_edit_fields.dart';
import 'package:submersion/features/media/presentation/widgets/media_info_attached_section.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../../helpers/mock_providers.dart';

/// The info panel's Attached to card (issue #5272): every record a photo is
/// on, as chips that open it; while the photo is unlocked, Remove on each
/// chip but the last and a button that attaches it to one more record.
void main() {
  const dive1 = MediaOwnerRef(MediaOwnerKind.dive, 'd1');
  const site1 = MediaOwnerRef(MediaOwnerKind.site, 's1');
  const hiddenSite = MediaOwnerRef(MediaOwnerKind.site, 'other-divers');

  MediaItem photo(MediaOwners owners, {MediaType type = MediaType.photo}) =>
      MediaItem(
        id: 'm1',
        owners: owners,
        mediaType: type,
        sourceType: MediaSourceType.platformGallery,
        takenAt: DateTime(2026),
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );

  EditSession<PhotoRecord> sittingOver(MediaItem item) =>
      EditSession<PhotoRecord>(
        PhotoRecord(item: item, species: const [], people: const []),
      );

  List<DocumentOwnerOption> sites([int extra = 0]) => [
    const DocumentOwnerOption('s1', 'Blue Hole'),
    const DocumentOwnerOption('s2', 'Steinwand'),
    for (var i = 0; i < extra; i++)
      DocumentOwnerOption('x$i', 'A site with a long name number $i'),
  ];

  Future<void> pump(
    WidgetTester tester,
    MediaItem item, {
    EditSession<PhotoRecord>? sitting,
    int extraSites = 0,
    double width = 500,
  }) async {
    List<DocumentOwnerOption> optionsOf(DocumentOwnerKind kind) =>
        switch (kind) {
          DocumentOwnerKind.dive => [
            DocumentOwnerOption(
              'd1',
              '#12',
              subtitle: 'Salt Pier',
              date: DateTime(2026, 9, 1, 9),
            ),
          ],
          DocumentOwnerKind.site => sites(extraSites),
          _ => const <DocumentOwnerOption>[],
        };

    tester.view.physicalSize = Size(width, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            body: SingleChildScrollView(
              child: MediaInfoAttachedSection(item: item, sitting: sitting),
            ),
          ),
        ),
        GoRoute(
          path: '/sites/:id',
          builder: (_, state) =>
              Scaffold(body: Text('SITE ${state.pathParameters['id']}')),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...await getBaseOverrides(),
          documentOwnerOptionsProvider.overrideWith(
            (ref, kind) async => optionsOf(kind),
          ),
          documentOwnerOptionsAmongProvider.overrideWith(
            (ref, key) async => [
              for (final o in optionsOf(key.kind))
                if (key.ids.split(',').contains(o.id)) o,
            ],
          ),
        ],
        child: MaterialApp.router(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder removeOf(String label) => find.byTooltip('Remove from $label');

  testWidgets('lists the records the diver can see, dives first', (
    tester,
  ) async {
    await pump(tester, photo(const MediaOwners([site1, hiddenSite, dive1])));

    expect(find.text('Attached to'), findsOneWidget);
    expect(find.byType(InputChip), findsNWidgets(2));
    expect(find.textContaining('#12'), findsOneWidget);
    final dive = tester.getTopLeft(find.textContaining('#12'));
    final site = tester.getTopLeft(find.text('Blue Hole'));
    expect(dive.dx < site.dx || dive.dy < site.dy, isTrue);
  });

  testWidgets('tapping a chip opens that record', (tester) async {
    await pump(tester, photo(const MediaOwners([dive1, site1])));
    await tester.tap(find.text('Blue Hole'));
    await tester.pumpAndSettle();
    expect(find.text('SITE s1'), findsOneWidget);
  });

  testWidgets('locked: no Remove and no attach button', (tester) async {
    await pump(tester, photo(const MediaOwners([dive1, site1])));
    expect(removeOf('Blue Hole'), findsNothing);
    expect(
      find.byKey(const ValueKey('media_info_attachedToAdd')),
      findsNothing,
    );
  });

  testWidgets('unlocked: Remove holds the removal in the sitting', (
    tester,
  ) async {
    final item = photo(const MediaOwners([dive1, site1]));
    final sitting = sittingOver(item);
    addTearDown(sitting.dispose);
    await pump(tester, item, sitting: sitting);

    await tester.tap(removeOf('Blue Hole'));
    await tester.pumpAndSettle();

    expect(find.text('Blue Hole'), findsNothing);
    expect(
      sitting.valueOf(photoOwnersField),
      MediaOwnerEdits.none.removing(site1),
    );
  });

  testWidgets('the last record has no Remove: Unlink takes it off', (
    tester,
  ) async {
    final item = photo(const MediaOwners([site1]));
    final sitting = sittingOver(item);
    addTearDown(sitting.dispose);
    await pump(tester, item, sitting: sitting);
    expect(removeOf('Blue Hole'), findsNothing);
  });

  testWidgets('attach to another record: picked from the diver\'s records, '
      'those it is on left out', (tester) async {
    final item = photo(const MediaOwners([dive1, site1]));
    final sitting = sittingOver(item);
    addTearDown(sitting.dispose);
    await pump(tester, item, sitting: sitting);

    await tester.tap(find.byKey(const ValueKey('media_info_attachedToAdd')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('owner-kind-personal')), findsNothing);
    expect(find.byKey(const ValueKey('owner-kind-course')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('owner-kind-site')));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ListTile, 'Blue Hole'), findsNothing);
    await tester.tap(find.widgetWithText(ListTile, 'Steinwand'));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(InputChip, 'Steinwand'), findsOneWidget);
    expect(
      sitting.valueOf(photoOwnersField),
      MediaOwnerEdits.none.adding(
        const MediaOwnerRef(MediaOwnerKind.site, 's2'),
      ),
    );
  });

  testWidgets('a signature stays on its one record', (tester) async {
    final item = photo(
      const MediaOwners([dive1, site1]),
      type: MediaType.instructorSignature,
    );
    final sitting = sittingOver(item);
    addTearDown(sitting.dispose);
    await pump(tester, item, sitting: sitting);
    expect(removeOf('Blue Hole'), findsNothing);
    expect(
      find.byKey(const ValueKey('media_info_attachedToAdd')),
      findsNothing,
    );
  });

  for (final width in [390.0, 1280.0]) {
    testWidgets('thirty records wrap without overflow at ${width.toInt()} px', (
      tester,
    ) async {
      final item = photo(
        MediaOwners([
          dive1,
          for (var i = 0; i < 29; i++)
            MediaOwnerRef(MediaOwnerKind.site, 'x$i'),
        ]),
      );
      final sitting = sittingOver(item);
      addTearDown(sitting.dispose);
      await pump(tester, item, sitting: sitting, extraSites: 29, width: width);
      expect(find.byType(InputChip), findsNWidgets(30));
      expect(tester.takeException(), isNull);
    });
  }
}
