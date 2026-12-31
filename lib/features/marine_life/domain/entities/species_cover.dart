import 'package:equatable/equatable.dart';

/// The picture a diver chose to stand for a species (issue #5027): a crop
/// when [identificationId] is set, else the whole tagged photo.
class SpeciesCover extends Equatable {
  const SpeciesCover({
    required this.speciesId,
    required this.mediaId,
    this.identificationId,
  });

  final String speciesId;
  final String mediaId;
  final String? identificationId;

  SpeciesCover copyWith({
    String? speciesId,
    String? mediaId,
    String? identificationId,
  }) => SpeciesCover(
    speciesId: speciesId ?? this.speciesId,
    mediaId: mediaId ?? this.mediaId,
    identificationId: identificationId ?? this.identificationId,
  );

  @override
  List<Object?> get props => [speciesId, mediaId, identificationId];
}

/// A species got another cover after the diver chose what to replace, such as
/// from a sync. That cover is kept.
class SpeciesCoverChangedException implements Exception {
  const SpeciesCoverChangedException(this.speciesId);

  final String speciesId;

  @override
  String toString() => 'SpeciesCoverChangedException: $speciesId';
}

/// One stored cover as a record of its own (issue #5694): whose it is, the
/// species' name, and no [mediaId] once the diver cleared it.
class SpeciesCoverRecord extends Equatable {
  const SpeciesCoverRecord({
    required this.id,
    required this.diverId,
    required this.speciesId,
    required this.speciesName,
    this.mediaId,
    this.identificationId,
  });

  final String id;
  final String diverId;
  final String speciesId;
  final String speciesName;
  final String? mediaId;
  final String? identificationId;

  @override
  List<Object?> get props => [
    id,
    diverId,
    speciesId,
    speciesName,
    mediaId,
    identificationId,
  ];
}
