import 'package:equatable/equatable.dart';

/// One difference a diver made to which dive types a site type adds (issue
/// #2026). A site type adds the dive types whose names match its own; a
/// [linked] row adds a pair the names do not match, and an unlinked row
/// switches a name match off. Pairs that agree with the name match have no
/// row.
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
