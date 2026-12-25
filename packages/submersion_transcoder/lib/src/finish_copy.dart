import 'dart:io';

import 'package:submersion_transcoder/src/mp4_recording_info.dart';
import 'package:submersion_transcoder/src/overlay_timeline.dart';

/// Puts back what an encoder does not keep in the copy [output] of [source]
/// (issue #3521): the video track's matrix, brought down with the copy to
/// [outputShortSide], and the [recording]'s location and date.
///
/// The matrix is written where the copy's is plain: an encoder that turned a
/// rotated clip's frames upright (Media Foundation) leaves it so. With
/// [replaceMatrix] it is written whatever the copy has, for one whose frames
/// are always as stored (Linux).
Future<void> finishCopy({
  required File source,
  required File output,
  required Mp4RecordingInfo recording,
  int? outputShortSide,
  bool replaceMatrix = false,
}) async {
  final copy = await readMp4RecordingInfo(output);
  // Done before the location is added: that rewrites the moov.
  final sourceMatrix = _scaledTranslation(
    recording.videoMatrix,
    await readMp4DisplaySize(source),
    outputShortSide,
  );
  final copyMatrix = copy.videoMatrix;
  if (sourceMatrix != null &&
      copyMatrix != null &&
      !_sameMatrix(sourceMatrix, copyMatrix) &&
      (replaceMatrix || _sameMatrix(copyMatrix, _identityMatrix))) {
    await setMp4VideoMatrix(output, sourceMatrix);
  }
  // An encoder that writes no location (Media Foundation) gets it added.
  final location = recording.location;
  if (location != null && copy.location == null) {
    await addMp4Location(output, location);
  }
  final created = recording.created;
  if (created != null) await stampMp4CreationTime(output, created);
}

const _identityMatrix = [0x10000, 0, 0, 0, 0x10000, 0, 0, 0, 0x40000000];

bool _sameMatrix(List<int> a, List<int> b) {
  for (var i = 0; i < 9; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// [matrix] (nine 16.16 values) with its translation brought down as a copy
/// of a [display]-sized source is to [shortSide] (issue #5143): the
/// translation is in stored pixels, so a turned clip made smaller must move
/// by its own size. Unchanged when nothing is brought down.
List<int>? _scaledTranslation(
  List<int>? matrix,
  ({int width, int height})? display,
  int? shortSide,
) {
  if (matrix == null || display == null || shortSide == null) return matrix;
  final out = scaledOutputSize(
    width: display.width,
    height: display.height,
    shortSide: shortSide,
  );
  final from = display.width < display.height ? display.width : display.height;
  final to = out.width < out.height ? out.width : out.height;
  if (to == from) return matrix;
  return [
    for (var i = 0; i < 9; i++)
      i == 6 || i == 7 ? (matrix[i] * to / from).round() : matrix[i],
  ];
}
