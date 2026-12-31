import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/domain/entities/media_scrubber_entry.dart';

/// `copyWith` can clear a nullable field back to null, as
/// `MediaLibraryEntry.copyWith` can (issue #5449).
void main() {
  final full = MediaScrubberEntry(
    id: 'a',
    takenAt: DateTime.utc(2026, 3, 4),
    fileName: 'IMG_1.jpg',
    fileSize: 1000,
    isFavorite: true,
    diveId: 'd1',
    diveNumber: 7,
    diveDateTime: DateTime.utc(2026, 3, 4),
    siteName: 'Blue Hole',
    siteId: 's1',
    attachedSiteName: 'Salt Pier',
    equipmentId: 'g1',
    attachedEquipmentName: 'Housing',
    diveCenterId: 'c1',
    attachedDiveCenterName: 'Buddy Dive',
  );

  test('omitted fields keep their values', () {
    expect(full.copyWith(), full);
    expect(full.copyWith(fileSize: 2000).fileSize, 2000);
    expect(full.copyWith(fileSize: 2000).diveId, 'd1');
  });

  test('an explicit null clears every nullable field', () {
    final cleared = full.copyWith(
      fileName: null,
      fileSize: null,
      diveId: null,
      diveNumber: null,
      diveDateTime: null,
      siteName: null,
      siteId: null,
      attachedSiteName: null,
      equipmentId: null,
      attachedEquipmentName: null,
      diveCenterId: null,
      attachedDiveCenterName: null,
    );
    expect(
      cleared,
      MediaScrubberEntry(
        id: 'a',
        takenAt: DateTime.utc(2026, 3, 4),
        isFavorite: true,
      ),
    );
  });
}
