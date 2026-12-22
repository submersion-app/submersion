import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/documents/domain/entities/document.dart';
import 'package:submersion/features/documents/domain/entities/document_page.dart';

/// The `document_owner_links` column of each non-personal owner kind.
const Map<DocumentOwnerKind, String> kDocumentOwnerColumns = {
  DocumentOwnerKind.dive: 'dive_id',
  DocumentOwnerKind.site: 'site_id',
  DocumentOwnerKind.trip: 'trip_id',
  DocumentOwnerKind.equipment: 'equipment_id',
  DocumentOwnerKind.course: 'course_id',
  DocumentOwnerKind.certification: 'certification_id',
  DocumentOwnerKind.buddy: 'buddy_id',
  DocumentOwnerKind.diveCenter: 'dive_center_id',
};

DateTime? _date(int? ms) =>
    ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);

/// The document of row [r], filed under [owners] (link rows, issue #5272;
/// hydrate a list with `withDocumentOwners`).
Document documentFromRow(
  DocumentRow r, {
  List<DocumentOwner> owners = const [],
}) => Document(
  id: r.id,
  diverId: r.diverId,
  sharedLibraryId: r.sharedLibraryId,
  owners: owners,
  type: DocumentType.fromStorage(r.type),
  title: r.title,
  issuer: r.issuer,
  referenceNumber: r.referenceNumber,
  issueDate: _date(r.issueDate),
  expiryDate: _date(r.expiryDate),
  reminderLeadDays: r.reminderLeadDays,
  emergencyPhone: r.emergencyPhone,
  phone: r.phone,
  isPrimary: r.isPrimary,
  notes: r.notes,
  createdAt: DateTime.fromMillisecondsSinceEpoch(r.createdAt),
  updatedAt: DateTime.fromMillisecondsSinceEpoch(r.updatedAt),
);

/// The row for [d]. Insurance-only fields are dropped for other types, so
/// a type change never leaves a stale primary flag or phone behind.
///
/// The owners are not columns: they are written as link rows (issue #5272).
DocumentsCompanion documentCompanion(Document d, {required int updatedAt}) {
  final insurance = d.type == DocumentType.insurance;
  return DocumentsCompanion(
    id: Value(d.id),
    diverId: Value(d.diverId),
    sharedLibraryId: Value(d.sharedLibraryId),
    type: Value(d.type.storage),
    title: Value(d.title),
    issuer: Value(d.issuer),
    referenceNumber: Value(d.referenceNumber),
    issueDate: Value(d.issueDate?.millisecondsSinceEpoch),
    expiryDate: Value(d.expiryDate?.millisecondsSinceEpoch),
    reminderLeadDays: Value(d.reminderLeadDays),
    emergencyPhone: Value(insurance ? d.emergencyPhone : null),
    phone: Value(insurance ? d.phone : null),
    isPrimary: Value(insurance && d.isPrimary),
    notes: Value(d.notes),
    createdAt: Value(d.createdAt.millisecondsSinceEpoch),
    updatedAt: Value(updatedAt),
  );
}

DocumentPage pageFromRow(DocumentPageRow r) => DocumentPage(
  id: r.id,
  documentId: r.documentId,
  pageIndex: r.pageIndex,
  side: DocumentPageSide.fromStorage(r.side),
  fileName: r.fileName,
  mimeType: r.mimeType,
  sizeBytes: r.sizeBytes,
  bytes: r.bytes,
  createdAt: DateTime.fromMillisecondsSinceEpoch(r.createdAt),
  updatedAt: DateTime.fromMillisecondsSinceEpoch(r.updatedAt),
  hlc: r.hlc,
  libraryFileId: r.libraryFileId,
);
