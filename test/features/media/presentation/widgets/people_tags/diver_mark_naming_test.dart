import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/media/data/repositories/media_people_repository.dart';
import 'package:submersion/features/media/domain/entities/media_person_tag.dart';
import 'package:submersion/features/media/domain/entities/photo_record.dart';
import 'package:submersion/features/media/presentation/pages/media_viewer_page.dart';
import 'package:submersion/features/media/presentation/widgets/media_viewer_toolbar.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/video_detections.dart';
import 'package:submersion/features/species_id/domain/entities/label_mode.dart';
import 'package:submersion/features/species_id/presentation/providers/diver_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/label_providers.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_controller.dart';

import 'package:submersion/features/species_id/presentation/widgets/track_label_view.dart';
import 'package:submersion/features/media/presentation/widgets/people_tags/face_box_layer.dart';
import '../../../../../helpers/test_database.dart';
import 'people_tag_test_host.dart';

const _mark = DetectedBox(
  box: IdentificationBox(x: 0.4, y: 0.25, width: 0.2, height: 0.5),
  score: 0.9,
);

/// Naming a found diver, or asking not to be asked about them (issue
/// #5887): held in the photo's sitting until Save, as hand tags are.
void main() {
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    // Labels shown with no model run: a fish scan on opening would start.
    marineLifeIdEnabled = false;
    marineLifeLabelsShown = true;
    addTearDown(resetMarineLifeIdEnabled);
    diverDetectionEnabled = true;
    addTearDown(resetDiverDetectionEnabled);
    await seedPeopleTagFixtures();
  });
  tearDown(tearDownTestDatabase);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  RecordEditController<PhotoRecord> controller(WidgetTester tester) =>
      RecordEditScope.maybeOf<PhotoRecord>(
        tester.element(find.byType(MediaViewerToolbar)),
      )!;

  final dot = find.byKey(const ValueKey('photo_diver_dot_0'));

  /// Opens the viewer on `p1` with one found diver, unlocked.
  Future<void> openUnlocked(
    WidgetTester tester, {
    LabelMode mode = LabelMode.names,
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(1200, 900);
    addTearDown(tester.view.reset);
    final shown = photoItem();
    await tester.runAsync(() async {
      await tester.pumpWidget(
        await peopleTagHost(
          MediaViewerPage(mediaList: [shown], initialMediaId: shown.id),
          overrides: [
            diverMarksProvider('p1').overrideWith((ref) async => const [_mark]),
            labelModeNotifierProvider.overrideWith(
              (ref) => LabelModeNotifier.unstored(mode),
            ),
          ],
        ),
      );
    });
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('viewer_unlock')));
    await settle(tester);
  }

  /// The offer to add a buddy to the dive, made after a buddy is picked.
  Future<void> dismissOffer(WidgetTester tester) async {
    tester
        .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
        .removeCurrentSnackBar();
    await settle(tester);
  }

  Future<List<MediaPeopleData>> tags(WidgetTester tester) async =>
      (await tester.runAsync(() => db.select(db.mediaPeople).get()))!;

  Future<List<MediaDiverDismissal>> dismissals(WidgetTester tester) async =>
      (await tester.runAsync(() => db.select(db.mediaDiverDismissals).get()))!;

  testWidgets('naming a found diver holds a tag on its box', (tester) async {
    await openUnlocked(tester);

    expect(dot, findsOneWidget);
    await tester.tap(dot);
    await settle(tester);
    expect(find.text('Who is this?'), findsOneWidget);
    await tester.tap(find.text('Alex'));
    await settle(tester);
    await dismissOffer(tester);

    expect(await tags(tester), isEmpty);
    final people = controller(tester).session!.working.people;
    expect(people.single.tag.buddyId, 'alex');
    final box = people.single.tag.box!;
    expect(box.x, closeTo(0.4, 1e-9));
    expect(box.width, closeTo(0.2, 1e-9));
    // The tag now covers the mark.
    expect(dot, findsNothing);
    // The named diver shows a name pill, as a named animal does, and no
    // people tag box (issue #5887).
    expect(
      find.descendant(of: find.byType(TrackPill), matching: find.text('Alex')),
      findsOneWidget,
    );
    expect(find.byType(FaceBoxFrame), findsNothing);
  });

  testWidgets('"Don\'t ask" holds a dismissal; Save writes it', (tester) async {
    await openUnlocked(tester);

    await tester.tap(dot);
    await settle(tester);
    await tester.ensureVisible(find.text("Don't ask about this one"));
    await tester.pumpAndSettle();
    await tester.tap(find.text("Don't ask about this one"));
    await settle(tester);

    expect(dot, findsNothing);
    expect(await dismissals(tester), isEmpty);
    expect(controller(tester).isDirty, isTrue);

    await tester.runAsync(() => controller(tester).save());
    await settle(tester);

    final saved = (await dismissals(tester)).single;
    expect(saved.mediaId, 'p1');
    expect(saved.boxX, closeTo(0.4, 1e-9));
    expect(saved.boxHeight, closeTo(0.5, 1e-9));
  });

  testWidgets('closing the picker holds nothing', (tester) async {
    await openUnlocked(tester);

    await tester.tap(dot);
    await settle(tester);
    await tester.tapAt(const Offset(10, 10));
    await settle(tester);

    expect(controller(tester).isDirty, isFalse);
    expect(dot, findsOneWidget);
  });

  testWidgets('naming someone already tagged moves their tag to the diver', (
    tester,
  ) async {
    await tester.runAsync(
      () => MediaPeopleRepository().addTag(
        mediaId: 'p1',
        buddyId: 'alex',
        box: const FaceBox(x: 0.05, y: 0.05, width: 0.1, height: 0.1),
      ),
    );
    await openUnlocked(tester);

    await tester.tap(dot);
    await settle(tester);
    await tester.tap(
      find.descendant(of: find.byType(ListTile), matching: find.text('Alex')),
    );
    await settle(tester);
    await dismissOffer(tester);

    final people = controller(tester).session!.working.people;
    expect(people, hasLength(1));
    expect(people.single.tag.box!.x, closeTo(0.4, 1e-9));
  });

  testWidgets('with animal labels off a named diver keeps its box', (
    tester,
  ) async {
    // Named on the diver's own box: with labels on it would be a pill.
    await tester.runAsync(
      () => MediaPeopleRepository().addTag(
        mediaId: 'p1',
        buddyId: 'alex',
        box: const FaceBox(x: 0.4, y: 0.25, width: 0.2, height: 0.5),
      ),
    );
    await openUnlocked(tester, mode: LabelMode.off);

    expect(find.byType(TrackPill), findsNothing);
    expect(find.byType(FaceBoxFrame), findsOneWidget);
  });
}
