import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/presentation/helpers/connector_video_share.dart';

MediaItem _video(String? name) => MediaItem(
  id: 'm1',
  mediaType: MediaType.video,
  sourceType: MediaSourceType.serviceConnector,
  connectorAccountId: 'immich1',
  remoteAssetId: 'a1',
  originalFilename: name,
  takenAt: DateTime.utc(2026, 7, 1),
  createdAt: DateTime.utc(2026, 7, 1),
  updatedAt: DateTime.utc(2026, 7, 1),
);

void main() {
  group('connectorVideoShareName', () {
    // The corrected copy is written to the share folder as
    // setExtension(shareFilename, '.mp4'); the download must never be that
    // file, or the encoder would read and write one file.
    for (final name in ['VID_1.mp4', 'GOPR0001.MP4', 'clip.mov', null]) {
      test('keeps the name of $name apart from its corrected copy', () {
        final item = _video(name);
        final download = connectorVideoShareName(item);
        final corrected = p.setExtension(item.shareFilename, '.mp4');

        expect(p.basename(download), item.shareFilename);
        expect(download.toLowerCase(), isNot(corrected.toLowerCase()));
        expect(p.dirname(download), isNot('.'));
      });
    }
  });

  test('isConnectorVideo is a photo service video only', () {
    expect(isConnectorVideo(_video('a.mp4')), isTrue);
    expect(
      isConnectorVideo(
        _video('a.mp4').copyWith(sourceType: MediaSourceType.localFile),
      ),
      isFalse,
    );
  });
}
