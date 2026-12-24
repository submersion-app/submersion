import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/features/media/domain/entities/diver_dismissal.dart';
import 'package:submersion/features/media/domain/entities/media_person_tag.dart';
import 'package:submersion/features/media/domain/entities/photo_record.dart';
import 'package:submersion/features/media/presentation/providers/media_diver_dismissal_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_people_providers.dart';
import 'package:submersion/features/species_id/domain/entities/label_mode.dart';
import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/video_detections.dart';
import 'package:submersion/features/species_id/presentation/providers/diver_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/label_providers.dart';
import 'package:submersion/features/species_id/presentation/widgets/photo_diver_layer.dart';
import 'package:submersion/features/species_id/presentation/widgets/track_label_view.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_app.dart';
import '../../media/presentation/support/media_widget_harness.dart';

const _left = DetectedBox(
  box: IdentificationBox(x: 0.1, y: 0.2, width: 0.2, height: 0.5),
  score: 0.9,
);
const _right = DetectedBox(
  box: IdentificationBox(x: 0.6, y: 0.2, width: 0.2, height: 0.5),
  score: 0.7,
);

/// Person dots on the divers a photo's check found (issue #5887).
void main() {
  setUp(() {
    marineLifeIdEnabled = true;
    addTearDown(resetMarineLifeIdEnabled);
  });

  Finder dot(int rank) => find.byKey(ValueKey('photo_diver_dot_$rank'));

  EditSession<PhotoRecord> openSitting({
    List<MediaPersonChip> people = const [],
  }) {
    final session = EditSession<PhotoRecord>(
      PhotoRecord(
        item: testMediaItem(id: 'm1'),
        species: const [],
        people: people,
      ),
    );
    addTearDown(session.dispose);
    return session;
  }

  Future<void> pump(
    WidgetTester tester, {
    List<DetectedBox> marks = const [_left, _right],
    List<DiverDismissal> dismissals = const [],
    LabelMode mode = LabelMode.names,
    EditSession<PhotoRecord>? sitting,
    bool editable = true,
  }) async {
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...overrides,
          diverMarksProvider('m1').overrideWith((ref) async => marks),
          diverDismissalsProvider('m1').overrideWith((ref) async => dismissals),
          mediaPeopleChipsProvider('m1').overrideWith((ref) async => const []),
          labelModeNotifierProvider.overrideWith(
            (ref) => LabelModeNotifier.unstored(mode),
          ),
        ],
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            height: 300,
            child: PhotoDiverLayer(
              item: testMediaItem(id: 'm1'),
              imageSize: const Size(400, 300),
              zoom: ValueNotifier((scale: 1.0, position: Offset.zero)),
              sitting: sitting ?? openSitting(),
              editable: editable,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('each found diver gets a person dot to tap', (tester) async {
    await pump(tester);

    expect(dot(0), findsOneWidget);
    expect(dot(1), findsOneWidget);
    expect(
      find.bySemanticsLabel('Unnamed diver, tap to name'),
      findsNWidgets(2),
    );
    // On the diver: the dot sits at the middle of its box.
    expect(tester.getCenter(dot(0)), const Offset(80, 135));
  });

  testWidgets('labels turned off show no dots', (tester) async {
    await pump(tester, mode: LabelMode.off);

    expect(dot(0), findsNothing);
  });

  testWidgets('a locked photo\'s dots take no tap', (tester) async {
    await pump(tester, editable: false);

    expect(find.bySemanticsLabel('Unnamed diver'), findsNWidgets(2));
    expect(find.bySemanticsLabel('Unnamed diver, tap to name'), findsNothing);
  });

  testWidgets('a dismissed diver and a tagged one get no dot', (tester) async {
    await pump(
      tester,
      dismissals: const [
        DiverDismissal(
          id: 'd1',
          mediaId: 'm1',
          box: IdentificationBox(x: 0.6, y: 0.2, width: 0.2, height: 0.5),
        ),
      ],
      sitting: openSitting(
        people: [
          MediaPersonChip(
            tag: MediaPersonTag(
              id: 't1',
              mediaId: 'm1',
              diverId: 'me',
              box: const FaceBox(x: 0.12, y: 0.22, width: 0.1, height: 0.1),
              createdAt: DateTime.utc(2026),
              updatedAt: DateTime.utc(2026),
            ),
          ),
        ],
      ),
    );

    expect(dot(0), findsNothing);
    expect(dot(1), findsNothing);
  });

  testWidgets('a named found diver gets a marker and a name pill', (
    tester,
  ) async {
    await pump(
      tester,
      sitting: openSitting(
        people: [
          MediaPersonChip(
            tag: MediaPersonTag(
              id: 't1',
              mediaId: 'm1',
              buddyId: 'b1',
              box: const FaceBox(x: 0.1, y: 0.2, width: 0.2, height: 0.5),
              createdAt: DateTime.utc(2026),
              updatedAt: DateTime.utc(2026),
            ),
            buddyName: 'Alex',
          ),
        ],
      ),
    );

    // Only the other diver keeps a dot to tap, at the middle of its mark.
    expect(dot(0), findsOneWidget);
    expect(dot(1), findsNothing);
    expect(tester.getCenter(dot(0)), const Offset(280, 135));
    expect(
      find.descendant(of: find.byType(TrackPill), matching: find.text('Alex')),
      findsOneWidget,
    );
    // The marker sits on the diver, the middle of the mark.
    expect(
      tester.getCenter(find.byKey(const ValueKey('photo_diver_marker_0'))),
      const Offset(80, 135),
    );
  });
}
