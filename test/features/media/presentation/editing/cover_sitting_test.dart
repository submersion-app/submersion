import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_header_fields.dart';
import 'package:submersion/features/media/presentation/editing/cover_sitting.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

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
}
