import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/editing/photo_viewer_unlink.dart';

/// The trip viewer's Unlink (issue #1746): a photo on the trip itself is
/// offered Unlink as a dive photo is.
void main() {
  MediaItem item({String? diveId, String? tripId}) => MediaItem(
    id: 'm',
    diveId: diveId,
    tripId: tripId,
    mediaType: MediaType.photo,
    takenAt: DateTime.utc(2026, 4, 12),
    createdAt: DateTime.utc(2026, 4, 12),
    updatedAt: DateTime.utc(2026, 4, 12),
  );

  test('the trip scope offers Unlink on trip and dive photos', () {
    expect(
      viewerOffersUnlink(ViewerUnlinkScope.trip, item(tripId: 't')),
      isTrue,
    );
    expect(
      viewerOffersUnlink(ViewerUnlinkScope.trip, item(diveId: 'd')),
      isTrue,
    );
    expect(viewerOffersUnlink(ViewerUnlinkScope.trip, item()), isFalse);
  });

  test('the dive scope still offers none on a trip photo', () {
    expect(
      viewerOffersUnlink(ViewerUnlinkScope.dive, item(tripId: 't')),
      isFalse,
    );
  });

  test("the trip viewer names a dive photo's Unlink for its dive", () {
    expect(
      viewerUnlinkLabelScope(ViewerUnlinkScope.trip, item(diveId: 'd')),
      ViewerUnlinkScope.dive,
    );
    expect(
      viewerUnlinkLabelScope(ViewerUnlinkScope.trip, item(tripId: 't')),
      ViewerUnlinkScope.trip,
    );
    expect(
      viewerUnlinkLabelScope(ViewerUnlinkScope.site, item(diveId: 'd')),
      ViewerUnlinkScope.site,
    );
  });
}
