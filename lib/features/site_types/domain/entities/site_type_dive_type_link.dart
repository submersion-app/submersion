import 'package:equatable/equatable.dart';

/// A diver's choice for one site type and dive type pair (issue #2026). A
/// site type adds the dive types whose names match its own; a [linked] row
/// adds the pair and an unlinked row leaves it out, whatever the names say.
/// A pair gets a row only once the diver changes it from the name match, and
/// keeps it after, even when changed back to agree.
class SiteTypeDiveTypeLink extends Equatable {
  final String id;
  final String diverId;
  final String siteTypeId;
  final String diveTypeId;
  final bool linked;
  final DateTime createdAt;
  final DateTime updatedAt;

  const SiteTypeDiveTypeLink({
    required this.id,
    required this.diverId,
    required this.siteTypeId,
    required this.diveTypeId,
    required this.linked,
    required this.createdAt,
    required this.updatedAt,
  });

  SiteTypeDiveTypeLink copyWith({
    String? id,
    String? diverId,
    String? siteTypeId,
    String? diveTypeId,
    bool? linked,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return SiteTypeDiveTypeLink(
      id: id ?? this.id,
      diverId: diverId ?? this.diverId,
      siteTypeId: siteTypeId ?? this.siteTypeId,
      diveTypeId: diveTypeId ?? this.diveTypeId,
      linked: linked ?? this.linked,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  List<Object?> get props => [
    id,
    diverId,
    siteTypeId,
    diveTypeId,
    linked,
    createdAt,
    updatedAt,
  ];
}
