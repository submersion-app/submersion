import 'package:equatable/equatable.dart';

/// One library row as the Library's scrubber labels it: only what its
/// values, markers and group labels read (issue #5449).
///
/// Times are wall-clock-as-UTC, as every media and dive time is.
class MediaScrubberEntry extends Equatable {
  const MediaScrubberEntry({
    required this.id,
    required this.takenAt,
    this.fileName,
    this.fileSize,
    this.isFavorite = false,
    this.diveId,
    this.diveNumber,
    this.diveDateTime,
    this.siteName,
    this.tripId,
    this.attachedTripName,
    this.siteId,
    this.attachedSiteName,
    this.equipmentId,
    this.attachedEquipmentName,
    this.diveCenterId,
    this.attachedDiveCenterName,
  });

  final String id;

  /// The library's date key: taken at, else created at.
  final DateTime takenAt;

  /// The name the File name sort orders by: the original file name, else
  /// the file path.
  final String? fileName;

  /// The hashed size in bytes; null until the media store has hashed it.
  final int? fileSize;
  final bool isFavorite;
  final String? diveId;
  final int? diveNumber;
  final DateTime? diveDateTime;

  /// The dive's site name.
  final String? siteName;

  /// The trip the row itself is attached to, and its name (issue #1746).
  final String? tripId;
  final String? attachedTripName;

  /// The site the row itself is attached to, and its name.
  final String? siteId;
  final String? attachedSiteName;
  final String? equipmentId;
  final String? attachedEquipmentName;
  final String? diveCenterId;
  final String? attachedDiveCenterName;

  /// Marks a [copyWith] argument the caller left out, so an explicit null
  /// clears the field.
  static const Object _undefined = Object();

  /// Sentinel-based for the nullable fields, as `MediaLibraryEntry.copyWith`
  /// is, so a caller can clear one back to null.
  MediaScrubberEntry copyWith({
    String? id,
    DateTime? takenAt,
    bool? isFavorite,
    Object? fileName = _undefined,
    Object? fileSize = _undefined,
    Object? diveId = _undefined,
    Object? diveNumber = _undefined,
    Object? diveDateTime = _undefined,
    Object? siteName = _undefined,
    Object? tripId = _undefined,
    Object? attachedTripName = _undefined,
    Object? siteId = _undefined,
    Object? attachedSiteName = _undefined,
    Object? equipmentId = _undefined,
    Object? attachedEquipmentName = _undefined,
    Object? diveCenterId = _undefined,
    Object? attachedDiveCenterName = _undefined,
  }) => MediaScrubberEntry(
    id: id ?? this.id,
    takenAt: takenAt ?? this.takenAt,
    isFavorite: isFavorite ?? this.isFavorite,
    fileName: fileName == _undefined ? this.fileName : fileName as String?,
    fileSize: fileSize == _undefined ? this.fileSize : fileSize as int?,
    diveId: diveId == _undefined ? this.diveId : diveId as String?,
    diveNumber: diveNumber == _undefined ? this.diveNumber : diveNumber as int?,
    diveDateTime: diveDateTime == _undefined
        ? this.diveDateTime
        : diveDateTime as DateTime?,
    siteName: siteName == _undefined ? this.siteName : siteName as String?,
    tripId: tripId == _undefined ? this.tripId : tripId as String?,
    attachedTripName: attachedTripName == _undefined
        ? this.attachedTripName
        : attachedTripName as String?,
    siteId: siteId == _undefined ? this.siteId : siteId as String?,
    attachedSiteName: attachedSiteName == _undefined
        ? this.attachedSiteName
        : attachedSiteName as String?,
    equipmentId: equipmentId == _undefined
        ? this.equipmentId
        : equipmentId as String?,
    attachedEquipmentName: attachedEquipmentName == _undefined
        ? this.attachedEquipmentName
        : attachedEquipmentName as String?,
    diveCenterId: diveCenterId == _undefined
        ? this.diveCenterId
        : diveCenterId as String?,
    attachedDiveCenterName: attachedDiveCenterName == _undefined
        ? this.attachedDiveCenterName
        : attachedDiveCenterName as String?,
  );

  @override
  List<Object?> get props => [
    id,
    takenAt,
    fileName,
    fileSize,
    isFavorite,
    diveId,
    diveNumber,
    diveDateTime,
    siteName,
    tripId,
    attachedTripName,
    siteId,
    attachedSiteName,
    equipmentId,
    attachedEquipmentName,
    diveCenterId,
    attachedDiveCenterName,
  ];
}
