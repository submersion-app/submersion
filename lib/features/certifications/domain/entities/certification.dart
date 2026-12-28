import 'dart:typed_data';

import 'package:equatable/equatable.dart';

import 'package:submersion/core/constants/enums.dart';

/// One (agency, level) recognition on a certification card. A card can grant
/// several at once -- e.g. an FFESSM Niveau 1 that is also a CMAS 1-star --
/// with no primary among them.
class CertificationCredential extends Equatable {
  /// A built-in agency's enum name or a custom agency id (issue #690).
  final String agency;

  /// A built-in level's enum name or a custom level id.
  final String? level;

  const CertificationCredential({required this.agency, this.level});

  Map<String, dynamic> toJson() => {
    'agency': agency,
    if (level != null) 'level': level,
  };

  /// Ids are kept verbatim: an id this build does not know (a custom agency
  /// not yet synced, a newer build's built-in) must survive a save, never
  /// collapse to "Other" (issue #690). A missing agency is Other.
  factory CertificationCredential.fromJson(Map<String, dynamic> json) =>
      CertificationCredential(
        agency: (json['agency'] as String?) ?? CertificationAgency.other.name,
        level: json['level'] as String?,
      );

  @override
  List<Object?> get props => [agency, level];
}

/// Represents a diver certification
class Certification extends Equatable {
  final String id;
  final String? diverId;

  /// Owner when this certification belongs to a buddy instead of the diver
  /// (issue #553). At most one of {diverId, buddyId} is set -- ownerless rows
  /// are allowed (legacy rows and the no-validated-diver fallback).
  final String? buddyId;
  final String name;

  /// A built-in agency's enum name or a custom agency id (issue #690).
  final String agency;

  /// A built-in level's enum name or a custom level id.
  final String? level;

  /// Extra recognitions the same card grants beyond [agency]/[level] (e.g. a
  /// CMAS 1-star equivalence on an FFESSM N1). Empty for a single-agency card.
  /// None of them outranks [agency]/[level]; the card simply is all of them.
  /// [credentials] is the full list, in the stable display order the UI uses.
  final List<CertificationCredential> additionalCredentials;

  /// The card number of the primary credential ([agency]/[level]).
  final String? cardNumber;

  /// The card numbers of [additionalCredentials], keyed by agency id (issue
  /// #5734): one course can issue two brevets with their own numbers, such
  /// as a VDST card and its CMAS brevet. A key for an agency the card no
  /// longer lists is ignored on display. Read a number through
  /// [cardNumberFor].
  final Map<String, String> credentialCardNumbers;
  final DateTime? issueDate;
  final DateTime? expiryDate;
  final String? instructorName;
  final String? instructorNumber;
  final String? instructorId;

  /// The course this certification came from (issue #2515). Read-only here:
  /// only CourseCertificationLinks writes `certifications.course_id`.
  final String? courseId;

  /// The buddy card that created this certification (issue #3728); null
  /// for one entered by hand.
  final String? cardId;
  final Uint8List? photoFront;
  final Uint8List? photoBack;

  /// False on a certification read without its card images (issue #3848):
  /// null photos then say nothing about the card, and saving it leaves the
  /// card as it is. Anything that draws or edits a card reads it in full.
  final bool cardImagesLoaded;
  final String notes;

  /// Set by the diver when the card no longer plays an active role (issue
  /// #5601): it is kept as a record, never warns and never counts.
  final bool isArchived;

  /// Whether the diver passport shows this card.
  final bool showInPassport;
  final DateTime createdAt;
  final DateTime updatedAt;

  const Certification({
    required this.id,
    this.diverId,
    this.buddyId,
    required this.name,
    required this.agency,
    this.level,
    this.additionalCredentials = const [],
    this.cardNumber,
    this.credentialCardNumbers = const {},
    this.issueDate,
    this.expiryDate,
    this.instructorName,
    this.instructorNumber,
    this.instructorId,
    this.courseId,
    this.cardId,
    this.photoFront,
    this.photoBack,
    this.cardImagesLoaded = true,
    this.notes = '',
    this.isArchived = false,
    this.showInPassport = true,
    required this.createdAt,
    required this.updatedAt,
  });

  /// Every (agency, level) this card grants. No entry is the primary one --
  /// they are equal recognitions -- but the list order is stable and is what
  /// the list tile, detail page and wallet card render: the row's own
  /// [agency]/[level] first, then [additionalCredentials] in stored order.
  /// Always at least one entry.
  List<CertificationCredential> get credentials => [
    CertificationCredential(agency: agency, level: level),
    ...additionalCredentials,
  ];

  /// The card number for the credential of [agencyId]: [cardNumber] for the
  /// primary agency, otherwise the entry in [credentialCardNumbers]. Null
  /// when the card holds no number for it, or does not list the agency.
  String? cardNumberFor(String agencyId) {
    if (agencyId == agency) return cardNumber;
    if (!additionalCredentials.any((c) => c.agency == agencyId)) return null;
    return credentialCardNumbers[agencyId];
  }

  /// The numbers of the extra credentials, as (agency id, number), in
  /// credential order: one entry per agency the card lists beyond its
  /// primary one that has a number. Numbers for agencies the card no longer
  /// lists are left out.
  List<({String agency, String number})> get additionalCardNumbers {
    final seen = <String>{agency};
    return [
      for (final c in additionalCredentials)
        if (seen.add(c.agency) &&
            (credentialCardNumbers[c.agency]?.trim().isNotEmpty ?? false))
          (agency: c.agency, number: credentialCardNumbers[c.agency]!.trim()),
    ];
  }

  /// Whether the card grants more than one agency's credential.
  bool get hasMultipleCredentials => additionalCredentials.isNotEmpty;

  /// Check if certification has any photos
  bool get hasPhotos => photoFront != null || photoBack != null;

  /// Check if certification is expired
  bool get isExpired {
    if (expiryDate == null) return false;
    return DateTime.now().isAfter(expiryDate!);
  }

  /// Check if certification expires within the given number of days
  bool expiresWithin(int days) {
    if (expiryDate == null) return false;
    final threshold = DateTime.now().add(Duration(days: days));
    return expiryDate!.isBefore(threshold) && !isExpired;
  }

  /// Days until expiry (null if no expiry date or already expired)
  int? get daysUntilExpiry {
    if (expiryDate == null || isExpired) return null;
    return expiryDate!.difference(DateTime.now()).inDays;
  }

  /// Human-readable expiry status
  String get expiryStatus {
    if (expiryDate == null) return 'No expiry';
    if (isExpired) return 'Expired';
    final days = daysUntilExpiry;
    if (days == null) return 'Unknown';
    if (days <= 30) return 'Expires in $days days';
    if (days <= 90) return 'Expires in ${(days / 30).round()} months';
    return 'Valid';
  }

  /// Create a copy with updated fields
  Certification copyWith({
    String? id,
    String? diverId,
    String? buddyId,
    String? name,
    String? agency,
    String? level,
    List<CertificationCredential>? additionalCredentials,
    String? cardNumber,
    Map<String, String>? credentialCardNumbers,
    DateTime? issueDate,
    DateTime? expiryDate,
    String? instructorName,
    String? instructorNumber,
    String? instructorId,
    String? courseId,
    String? cardId,
    Uint8List? photoFront,
    Uint8List? photoBack,
    bool? cardImagesLoaded,
    String? notes,
    bool? isArchived,
    bool? showInPassport,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Certification(
      id: id ?? this.id,
      diverId: diverId ?? this.diverId,
      buddyId: buddyId ?? this.buddyId,
      name: name ?? this.name,
      agency: agency ?? this.agency,
      level: level ?? this.level,
      additionalCredentials:
          additionalCredentials ?? this.additionalCredentials,
      cardNumber: cardNumber ?? this.cardNumber,
      credentialCardNumbers:
          credentialCardNumbers ?? this.credentialCardNumbers,
      issueDate: issueDate ?? this.issueDate,
      expiryDate: expiryDate ?? this.expiryDate,
      instructorName: instructorName ?? this.instructorName,
      instructorNumber: instructorNumber ?? this.instructorNumber,
      instructorId: instructorId ?? this.instructorId,
      courseId: courseId ?? this.courseId,
      cardId: cardId ?? this.cardId,
      photoFront: photoFront ?? this.photoFront,
      photoBack: photoBack ?? this.photoBack,
      cardImagesLoaded: cardImagesLoaded ?? this.cardImagesLoaded,
      notes: notes ?? this.notes,
      isArchived: isArchived ?? this.isArchived,
      showInPassport: showInPassport ?? this.showInPassport,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  /// Create a copy with photos explicitly cleared
  Certification clearPhotos({bool clearFront = false, bool clearBack = false}) {
    return Certification(
      id: id,
      diverId: diverId,
      buddyId: buddyId,
      name: name,
      agency: agency,
      level: level,
      additionalCredentials: additionalCredentials,
      cardNumber: cardNumber,
      credentialCardNumbers: credentialCardNumbers,
      issueDate: issueDate,
      expiryDate: expiryDate,
      instructorName: instructorName,
      instructorNumber: instructorNumber,
      instructorId: instructorId,
      courseId: courseId,
      cardId: cardId,
      photoFront: clearFront ? null : photoFront,
      photoBack: clearBack ? null : photoBack,
      cardImagesLoaded: cardImagesLoaded,
      notes: notes,
      isArchived: isArchived,
      showInPassport: showInPassport,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }

  /// Create a new certification with default values
  factory Certification.empty() {
    final now = DateTime.now();
    return Certification(
      id: '',
      name: '',
      agency: CertificationAgency.padi.name,
      createdAt: now,
      updatedAt: now,
    );
  }

  @override
  List<Object?> get props => [
    id,
    diverId,
    buddyId,
    name,
    agency,
    level,
    additionalCredentials,
    cardNumber,
    credentialCardNumbers,
    issueDate,
    expiryDate,
    instructorName,
    instructorNumber,
    instructorId,
    courseId,
    cardId,
    photoFront,
    photoBack,
    cardImagesLoaded,
    notes,
    isArchived,
    showInPassport,
    createdAt,
    updatedAt,
  ];
}
