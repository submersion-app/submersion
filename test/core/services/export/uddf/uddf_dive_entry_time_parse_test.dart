import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/export/uddf/uddf_full_import_service.dart';

/// A dive's `<entrytime>` reads as its wall clock flagged UTC, the way its
/// `<datetime>` does. Read as an instant, a time with no zone came back as
/// local and one with an offset was moved by it, so the entry stood hours off
/// the start, and the importer, which starts a logged dive at its entry time
/// on the same day (issue #5702), would have moved the start with it.
void main() {
  final service = UddfFullImportService();

  String uddf(String entryTime) =>
      '''
<uddf version="3.2.3">
  <profiledata>
    <repetitiongroup>
      <dive id="dive-1">
        <informationbeforedive>
          <datetime>2026-12-13T09:01:00</datetime>
          <entrytime>$entryTime</entrytime>
        </informationbeforedive>
      </dive>
    </repetitiongroup>
  </profiledata>
</uddf>''';

  Future<DateTime?> entryOf(String entryTime) async {
    final result = await service.importAllDataFromUddf(uddf(entryTime));
    return result.dives.single['entryTime'] as DateTime?;
  }

  final wallClock = DateTime.utc(2026, 12, 13, 8, 38);

  test('a time with no zone is the wall clock, flagged UTC', () async {
    expect(await entryOf('2026-12-13T08:38:00'), wallClock);
  });

  test('a time with an offset keeps its digits', () async {
    expect(await entryOf('2026-12-13T08:38:00+02:00'), wallClock);
  });

  test('a time the app wrote, flagged Z, reads as it was', () async {
    expect(await entryOf('2026-12-13T08:38:00.000Z'), wallClock);
  });
}
