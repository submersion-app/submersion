import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_header_fields.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/presentation/editing/cover_sitting.dart';
import 'package:submersion/shared/selection/bulk_action.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../support/media_widget_harness.dart';

/// Unlinking the held cover's photo in a sitting clears the held cover, so
/// the band stops showing a photo that is on its way out (issue #2023).
void main() {
  EditSession<Dive> session() => EditSession(
    Dive(id: 'd1', dateTime: DateTime.utc(2027, 3, 7), coverMediaId: 'm1'),
  );

  test('unlinking the held cover clears it', () {
    final s = session();
    unlinkMediaClearingCover(s, {'m1', 'm2'}, diveCoverField);
    expect(s.valueOf(diveCoverField), isNull);
  });

  test('unlinking a held cover that still qualifies keeps it', () {
    final s = session();
    unlinkMediaClearingCover(
      s,
      {'m1', 'm2'},
      diveCoverField,
      stillQualifies: {'m1'},
    );
    expect(s.valueOf(diveCoverField), 'm1');
  });

  test('unlinking another photo keeps it', () {
    final s = session();
    unlinkMediaClearingCover(s, {'m2'}, diveCoverField);
    expect(s.valueOf(diveCoverField), 'm1');
  });

  // A video may be a cover (issue #5767), so checking one in an open media
  // card offers it as the cover, as the chooser does; a document never.
  group('Use as cover photo', () {
    Future<BulkAction?> actionFor(
      WidgetTester tester,
      MediaType type, {
      MediaSourceType sourceType = MediaSourceType.localFile,
    }) async {
      final s = session();
      addTearDown(s.dispose);
      BulkAction? action;
      await tester.pumpWidget(
        await mediaTestApp(
          home: Builder(
            builder: (context) {
              action = coverSelectionAction(
                context,
                editing: s,
                field: diveCoverField,
                checkedIds: const {'m2'},
                media: [
                  testMediaItem(
                    id: 'm2',
                    mediaType: type,
                    sourceType: sourceType,
                  ),
                ],
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      return action;
    }

    testWidgets('is offered for a checked photo or video', (tester) async {
      expect(await actionFor(tester, MediaType.photo), isNotNull);
      expect(await actionFor(tester, MediaType.video), isNotNull);
    });

    testWidgets('is not offered for a checked document', (tester) async {
      expect(await actionFor(tester, MediaType.document), isNull);
    });

    // A buddy signature parses as a photo and only its source type marks
    // it; the cover rule rejects it, so Save would drop the choice.
    testWidgets('is not offered for a checked signature', (tester) async {
      expect(await actionFor(tester, MediaType.instructorSignature), isNull);
      expect(
        await actionFor(
          tester,
          MediaType.photo,
          sourceType: MediaSourceType.signature,
        ),
        isNull,
      );
    });
  });
}
