/// The named divers an export carries (issue #5887), as plain values an
/// isolate can take: no widgets, no providers.
library;

import 'package:equatable/equatable.dart';

import 'package:submersion/features/species_id/domain/entities/media_identification.dart';
import 'package:submersion/features/species_id/domain/entities/track_sample.dart';
import 'package:submersion/features/species_id/domain/services/video_diver_rules.dart';

/// A tag's moment on a named diver's track and the name it gives, already
/// as shown ("Me", or the buddy's name).
class DiverNameMoment extends Equatable {
  const DiverNameMoment({required this.ms, required this.name});

  final int ms;
  final String name;

  @override
  List<Object?> get props => [ms, name];
}

/// One diver followed through a video whom a saved people tag names: where
/// they were at each sample, and the moments of the tags naming them.
class ExportedDiverTrack extends Equatable {
  const ExportedDiverTrack({
    required this.trackId,
    required this.path,
    required this.names,
  });

  final String trackId;
  final List<TrackSample> path;

  /// Never empty.
  final List<DiverNameMoment> names;

  /// The name shown at [ms]: the tag nearest in time, the earlier on a tie,
  /// as the player shows it.
  String nameAt(int ms) => nearestInTime(names, (n) => n.ms, ms)!.name;

  @override
  List<Object?> get props => [trackId, path, names];
}

/// A diver found on a photo whom a saved people tag names.
class ExportedDiverMark extends Equatable {
  const ExportedDiverMark({required this.box, required this.name});

  final IdentificationBox box;
  final String name;

  @override
  List<Object?> get props => [box, name];
}
