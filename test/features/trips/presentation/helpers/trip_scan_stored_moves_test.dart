import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/media/data/services/trip_media_scanner.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/trips/presentation/helpers/trip_scan_actions.dart';

/// The Scan offers to move only trip photos already stored (issue #1746):
/// one a sitting holds from an earlier Scan has no stored row to move.
void main() {
  final dive = Dive(id: 'd1', dateTime: DateTime.utc(2026, 4, 12, 10));

  MediaItem row(String id) => MediaItem(
    id: id,
    tripId: 'T',
    mediaType: MediaType.photo,
    takenAt: DateTime.utc(2026, 4, 12, 10, 5),
    createdAt: DateTime.utc(2026, 4, 12),
    updatedAt: DateTime.utc(2026, 4, 12),
  );

  test('held rows are left out of the moves, and an emptied dive goes', () {
    final result = ScanResult(
      matchedByDive: const {},
      unmatched: const [],
      alreadyLinkedCount: 2,
      movable: {
        dive: [row('stored'), row('held')],
      },
    );

    final shown = withStoredMovesOnly(result, {'stored'});
    expect(shown.movable[dive]!.map((m) => m.id), ['stored']);
    expect(withStoredMovesOnly(result, const {}).movable, isEmpty);
    expect(shown.alreadyLinkedCount, 2);
  });

  test('a stored photo whose move the sitting already holds, or with no '
      'capture time, is not offered again', () {
    final ids = storedMovableIds(
      stored: [row('free'), row('moved'), row('undated')],
      held: [row('moved').copyWith(diveId: 'd1', tripId: null)],
      undated: {'undated'},
    );

    expect(ids, {'free'});
  });
}
