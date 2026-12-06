import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/trips/data/repositories/trip_media_repository.dart';
import 'package:submersion/features/trips/presentation/helpers/trip_photos_delete_line.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

/// The trip delete confirmation says how many photos on the trip itself
/// go with it (issue #1746, decision 7).
class _Counts extends TripMediaRepository {
  _Counts(this.byTrip);

  final Map<String, int> byTrip;

  @override
  Future<int> countTripOnlyMedia(List<String> tripIds) async =>
      tripIds.fold<int>(0, (sum, id) => sum + (byTrip[id] ?? 0));
}

class _Failing extends TripMediaRepository {
  @override
  Future<int> countTripOnlyMedia(List<String> tripIds) =>
      Future.error(StateError('no database'));
}

void main() {
  final l10n = AppLocalizationsEn();

  test('delete confirmation names the trip photo count', () async {
    final line = await tripPhotosDeleteLine(l10n, _Counts({'t1': 3}), ['t1']);
    expect(line, contains('3 photos kept on the trip itself'));
  });

  test('several trips add up', () async {
    final line = await tripPhotosDeleteLine(l10n, _Counts({'a': 1, 'b': 2}), [
      'a',
      'b',
    ]);
    expect(line, contains('3 photos'));
  });

  test('a count that cannot be read leaves the note out', () async {
    expect(await tripPhotosDeleteLine(l10n, _Failing(), ['t1']), isNull);
  });

  test('no note when the trip has no photos of its own', () async {
    expect(await tripPhotosDeleteLine(l10n, _Counts({}), ['t1']), isNull);
  });
}
