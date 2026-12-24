import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/media/domain/entities/media_person_tag.dart';
import 'package:submersion/features/media/domain/overlay_export/exported_divers.dart';
import 'package:submersion/features/species_id/domain/entities/diver_track.dart';
import 'package:submersion/features/species_id/domain/entities/video_detections.dart';
import 'package:submersion/features/species_id/domain/services/diver_rules.dart';
import 'package:submersion/features/species_id/domain/services/video_diver_rules.dart';

final _log = LoggerService.forClass(ExportedDiverRead);

/// An item's named divers, as an export reads them (issue #5887): a video's
/// tracks or a photo's marks.
class ExportedDiverRead {
  const ExportedDiverRead({this.tracks = const [], this.marks = const []});

  final List<ExportedDiverTrack> tracks;
  final List<ExportedDiverMark> marks;
}

/// The name [chip] gives, as the viewer shows it: [me] for the diver's own
/// tag, else the buddy's name, trimmed; null when nothing would show, so no
/// blank pill is burned into a file.
String? _nameOf(MediaPersonChip chip, String me) {
  final name = (chip.tag.isMe ? me : (chip.buddyName ?? '')).trim();
  return name.isEmpty ? null : name;
}

/// The tracks of [tracks] a tag of [chips] names, by the player's rule
/// ([tagsNamingTracks]), each with the moments and names of its tags. A
/// track nobody names, and a tag with no name to show, are left out.
List<ExportedDiverTrack> exportedDiverTracks(
  List<DiverTrack> tracks,
  List<MediaPersonChip> chips, {
  required String me,
}) {
  final byTag = {for (final c in chips) c.tag.id: c};
  final named = tagsNamingTracks(tracks, [for (final c in chips) c.tag]);
  return [
    for (final track in tracks)
      if (named[track.id] case final tags?)
        if ([
              for (final tag in tags)
                if (_nameOf(byTag[tag.id]!, me) case final name?)
                  DiverNameMoment(
                    ms: tag.videoPosition!.inMilliseconds,
                    name: name,
                  ),
            ]
            case final names when names.isNotEmpty)
          ExportedDiverTrack(trackId: track.id, path: track.path, names: names),
  ];
}

/// The marks of [marks] a tag of [chips] names, by the photo viewer's rule
/// ([diverPillTags]), each with its name. A tag with no box names no mark.
List<ExportedDiverMark> exportedDiverMarks(
  List<DetectedBox> marks,
  List<MediaPersonChip> chips, {
  required String me,
}) {
  final boxed = [
    for (final c in chips)
      if (c.tag.box != null) c,
  ];
  final pills = diverPillTags(marks, [for (final c in boxed) c.tag.box!]);
  return [
    for (final MapEntry(key: m, value: t) in pills.entries)
      if (_nameOf(boxed[t], me) case final name?)
        ExportedDiverMark(box: marks[m].box, name: name),
  ];
}

/// Reads an item's named divers for an export, through the readers given,
/// as [resolveEnrichment] reads its enrichment. Nothing is read unless
/// diver names are [shown]; a [video]'s tracks are read only with a diver
/// model installed ([peopleDetectorPath]), as the player draws them, while
/// a photo's marks are drawn whatever pack is installed, as the photo
/// viewer draws them. A read that fails is logged and carries no divers.
Future<ExportedDiverRead> readExportedDivers({
  required bool video,
  required bool shown,
  required Future<String?> Function() peopleDetectorPath,
  required Future<List<MediaPersonChip>?> Function() chips,
  required Future<List<DiverTrack>?> Function() tracks,
  required Future<List<DetectedBox>?> Function() marks,
  required String me,
}) async {
  if (!shown) return const ExportedDiverRead();
  try {
    if (video) {
      if (await peopleDetectorPath() == null) return const ExportedDiverRead();
      final found = await tracks() ?? const [];
      if (found.isEmpty) return const ExportedDiverRead();
      return ExportedDiverRead(
        tracks: exportedDiverTracks(found, await chips() ?? const [], me: me),
      );
    }
    final found = await marks() ?? const [];
    if (found.isEmpty) return const ExportedDiverRead();
    return ExportedDiverRead(
      marks: exportedDiverMarks(found, await chips() ?? const [], me: me),
    );
  } on Object catch (e, stackTrace) {
    _log.warning(
      'Reading an item\'s named divers failed',
      error: e,
      stackTrace: stackTrace,
    );
    return const ExportedDiverRead();
  }
}
