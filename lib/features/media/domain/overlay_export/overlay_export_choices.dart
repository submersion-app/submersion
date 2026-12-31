import 'dart:ui';

import 'package:equatable/equatable.dart';

/// How large an export's overlay is drawn (issue #5143), as a factor on the
/// layout's reference scale.
enum OverlaySize {
  small('small', 0.75),
  medium('medium', 1.0),
  large('large', 1.4);

  const OverlaySize(this.id, this.factor);

  /// Stored in preferences.
  final String id;
  final double factor;

  static OverlaySize fromId(String? id) =>
      values.firstWhere((v) => v.id == id, orElse: () => medium);
}

/// The size an exported video is brought down to (issue #5143): its short
/// side, or null to keep the source's.
enum ExportResolution {
  original('original', null),
  p1080('1080p', 1080),
  p720('720p', 720);

  const ExportResolution(this.id, this.shortSide);

  /// Stored in preferences.
  final String id;
  final int? shortSide;

  static ExportResolution fromId(String? id) =>
      values.firstWhere((v) => v.id == id, orElse: () => original);
}

/// What the Export with overlays sheet draws into a photo or video (issue
/// #5143). Positions are fractions of each layer's movable range, as the
/// viewer's dive computer face uses (0, 0 the inset top-left corner).
class OverlayExportChoices extends Equatable {
  const OverlayExportChoices({
    this.face = true,
    this.profile = true,
    this.species = true,
    this.divers = false,
    this.size = OverlaySize.medium,
    this.resolution = ExportResolution.original,
    this.faceFraction = const Offset(1, 0),
    this.profileFraction = const Offset(1, 1),
  });

  /// The dive computer face.
  final bool face;

  /// The mini dive profile.
  final bool profile;

  /// The species names on the animals.
  final bool species;

  /// The names of the divers named in the media (issue #5887). Off until
  /// the diver turns it on: a buddy's name goes into a shared file only by
  /// choice.
  final bool divers;

  final OverlaySize size;

  /// Videos only; photos keep their size.
  final ExportResolution resolution;

  final Offset faceFraction;
  final Offset profileFraction;

  OverlayExportChoices copyWith({
    bool? face,
    bool? profile,
    bool? species,
    bool? divers,
    OverlaySize? size,
    ExportResolution? resolution,
    Offset? faceFraction,
    Offset? profileFraction,
  }) => OverlayExportChoices(
    face: face ?? this.face,
    profile: profile ?? this.profile,
    species: species ?? this.species,
    divers: divers ?? this.divers,
    size: size ?? this.size,
    resolution: resolution ?? this.resolution,
    faceFraction: faceFraction ?? this.faceFraction,
    profileFraction: profileFraction ?? this.profileFraction,
  );

  @override
  List<Object?> get props => [
    face,
    profile,
    species,
    divers,
    size,
    resolution,
    faceFraction,
    profileFraction,
  ];
}
