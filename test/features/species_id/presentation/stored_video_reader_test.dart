import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/species_id/presentation/providers/carry_on_providers.dart';

import '../../media/presentation/support/media_widget_harness.dart';

/// A scan carried on in the background reads a video only from a copy on
/// this device, found without any fallback that could download it (issue
/// #5334).
void main() {
  final item = testMediaItem(id: 'v1', mediaType: MediaType.video);
  late List<String> opened;

  setUp(() => opened = []);

  Future<String?> readFrom(String path) async {
    opened.add(path);
    return path;
  }

  test('a video with no copy here is not opened', () async {
    final reader = await storedVideoReaderOf(
      item,
      pathOf: (_) async => null,
      access: <T>(String path, Future<T> Function(String path) read) =>
          read(path),
    );
    expect(reader, isNull);
  });

  test('a video with a copy here is read from that copy', () async {
    final reader = await storedVideoReaderOf(
      item,
      pathOf: (_) async => '/here/v1.mp4',
      access: <T>(String path, Future<T> Function(String path) read) =>
          read(path),
    );
    expect(await reader!(readFrom), '/here/v1.mp4');
    expect(opened, ['/here/v1.mp4']);
  });
}
