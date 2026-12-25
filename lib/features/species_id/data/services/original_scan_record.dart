import 'package:submersion/features/species_id/data/services/video_identification_scan.dart';

/// Readers that read the original of a video on a server rather than its
/// smaller copy (issue #6158). A mark on the reader itself, so a scan is
/// told by what it really read, however that reader reached it.
final Expando<bool> _originals = Expando<bool>('readsOriginal');

/// Marks [reader] as reading an original.
VideoFileReader markOriginalReader(VideoFileReader reader) {
  _originals[reader] = true;
  return reader;
}

/// Whether [reader] was marked as reading an original.
bool readsOriginal(VideoFileReader reader) => _originals[reader] ?? false;
