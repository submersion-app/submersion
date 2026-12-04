import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/species_id/data/services/video_identification_scan.dart';
import 'package:submersion/features/species_id/presentation/providers/carry_on_providers.dart';

import '../../media/presentation/support/media_widget_harness.dart';

/// A scan carried on in the background reads a video only from a copy on
/// this device (issue #5334).
void main() {
  final item = testMediaItem(id: 'v1', mediaType: MediaType.video);
  late List<String> opened;

  setUp(() => opened = []);

  Future<VideoFileReader?> open(MediaItem item) async {
    opened.add(item.id);
    return <T>(Future<T> Function(String path) read) => read('/v1.mp4');
  }

  test('a video with no copy here is not opened', () async {
    final reader = await storedVideoReaderOf(
      item,
      onDevice: (_) async => false,
      open: open,
    );
    expect(reader, isNull);
    expect(opened, isEmpty);
  });

  test('a video with a copy here is opened', () async {
    final reader = await storedVideoReaderOf(
      item,
      onDevice: (_) async => true,
      open: open,
    );
    expect(reader, isNotNull);
    expect(opened, ['v1']);
  });
}
