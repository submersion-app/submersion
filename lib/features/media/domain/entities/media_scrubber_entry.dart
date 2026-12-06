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

  /// The site the row itself is attached to, and its name.
  final String? siteId;
  final String? attachedSiteName;
  final String? equipmentId;
  final String? attachedEquipmentName;
  final String? diveCenterId;
  final String? attachedDiveCenterName;

  MediaScrubberEntry copyWith({
    String? id,
    DateTime? takenAt,
    String? fileName,
    int? fileSize,
    bool? isFavorite,
    String? diveId,
    int? diveNumber,
    DateTime? diveDateTime,
    String? siteName,
    String? siteId,
    String? attachedSiteName,
    String? equipmentId,
    String? attachedEquipmentName,
    String? diveCenterId,
    String? attachedDiveCenterName,
  }) => MediaScrubberEntry(
    id: id ?? this.id,
    takenAt: takenAt ?? this.takenAt,
    fileName: fileName ?? this.fileName,
    fileSize: fileSize ?? this.fileSize,
    isFavorite: isFavorite ?? this.isFavorite,
    diveId: diveId ?? this.diveId,
    diveNumber: diveNumber ?? this.diveNumber,
    diveDateTime: diveDateTime ?? this.diveDateTime,
    siteName: siteName ?? this.siteName,
    siteId: siteId ?? this.siteId,
    attachedSiteName: attachedSiteName ?? this.attachedSiteName,
    equipmentId: equipmentId ?? this.equipmentId,
    attachedEquipmentName: attachedEquipmentName ?? this.attachedEquipmentName,
    diveCenterId: diveCenterId ?? this.diveCenterId,
    attachedDiveCenterName:
        attachedDiveCenterName ?? this.attachedDiveCenterName,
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
    siteId,
    attachedSiteName,
    equipmentId,
    attachedEquipmentName,
    diveCenterId,
    attachedDiveCenterName,
  ];
}
