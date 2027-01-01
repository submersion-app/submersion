import 'dart:typed_data';

import 'package:pdf/pdf.dart';

import 'package:submersion/core/constants/pdf_templates.dart';
import 'package:submersion/features/equipment/domain/models/equipment_arrangement.dart';
import 'package:submersion/core/services/pdf_templates/pdf_date_formatter.dart';
import 'package:submersion/core/services/pdf_templates/pdf_localization.dart';
import 'package:submersion/core/services/pdf_templates/pdf_profile_series.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_roles/domain/entities/dive_role.dart';
import 'package:submersion/features/dive_types/domain/entities/dive_type_entity.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/signatures/domain/entities/signature.dart';
import 'package:submersion/features/certification_agencies/domain/certification_catalog.dart';

/// Abstract base class for PDF template builders.
///
/// Each template implementation provides a specific layout and style
/// for the exported dive logbook PDF. Templates should implement
/// [buildPdf] to generate the PDF bytes.
abstract class PdfTemplateBuilder {
  /// The template type this builder implements.
  PdfTemplate get templateType;

  /// Human-readable name for the template.
  String get displayName => templateType.displayName;

  /// Short description for UI display.
  String get description => templateType.description;

  /// Build the complete PDF document.
  ///
  /// Parameters:
  /// - [dives]: List of dives to include in the logbook
  /// - [pageSize]: Page size for the PDF (A4 or Letter)
  /// - [dates]: Date and time rendering for the diver's preferences (#964)
  /// - [units]: Depth, temperature and pressure rendering for the diver's
  ///   unit settings. Dive fields are stored metric, so every displayed
  ///   measurement goes through this rather than a literal suffix.
  /// - [title]: Title for the logbook cover page. Null prints the logbook
  ///   title in [localization]'s language.
  /// - [diveSignatures]: Map of dive ID to list of signatures for that dive
  /// - [certifications]: Optional list of certifications to include
  /// - [diver]: Optional diver profile for personalization
  /// - [profiles]: Downsampled depth profiles keyed by dive id. Absent or
  ///   empty entries mean the dive has no samples and its chart region is
  ///   omitted. Loaded by the caller because [getAllDives] does not hydrate
  ///   profiles.
  /// - [diverPhoto]: Decoded portrait bytes. Loaded by the caller; templates
  ///   never touch the file system.
  /// - [includeVerificationAreas]: Adds an official stamp box and large
  ///   signature blocks, for logbooks presented to an agency.
  /// - [printCenterStamps]: Fills those stamp boxes with the stamp saved for
  ///   each dive's center. Off, they stay empty for a hand stamp (#6013).
  /// - [diveTypesById]: The diver's `dive_types` rows, so each type prints
  ///   under the name the diver gave it (#1834). An id with no row falls
  ///   back to a name rebuilt from the id.
  /// - [diveRolesById]: The diver's `dive_roles` rows, so the diver's own
  ///   roles print by name (#1221). An id with no row prints its raw id.
  /// - [equipmentSetNamesById]: Every equipment set's name by id, so a dive
  ///   names the sets its gear came from (#2031). A set with no entry is
  ///   left unnamed.
  /// - [generatedAt]: The moment the logbook is stamped as generated,
  ///   defaulting to now. Passed in so two exports of the same data can be
  ///   made identical: a stamp that ticks over a minute can change the
  ///   embedded font subset, and with it the document's size (#2446).
  /// - [localization]: The language the document prints in (#2252). Null
  ///   prints English, which is what every caller got before the choice
  ///   existed.
  ///
  /// Returns the PDF document as a byte array.
  Future<List<int>> buildPdf({
    required List<Dive> dives,
    required PdfPageSize pageSize,
    required PdfDateFormatter dates,
    required UnitFormatter units,
    // Each dive's annotation id to its m:ss (#4109), so a linked passage in
    // the notes prints its time.
    Map<String, Map<String, String>> annotationTimesByDive = const {},
    String? title,
    Map<String, List<Signature>>? diveSignatures,
    List<Certification>? certifications,
    CertificationCatalog? certificationCatalog,
    Diver? diver,
    Map<String, PdfProfileSeries>? profiles,
    Uint8List? diverPhoto,
    bool includeVerificationAreas = false,
    bool printCenterStamps = false,
    EquipmentArrangement gearArrangement = EquipmentArrangement.defaults,
    Map<String, DiveTypeEntity> diveTypesById = const {},
    Map<String, DiveRole> diveRolesById = const {},
    Map<String, String> equipmentSetNamesById = const {},
    DateTime? generatedAt,
    PdfLocalization? localization,
  });

  /// Convert [PdfPageSize] to the pdf package's [PdfPageFormat].
  PdfPageFormat getPageFormat(PdfPageSize pageSize) {
    switch (pageSize) {
      case PdfPageSize.a4:
        return PdfPageFormat.a4;
      case PdfPageSize.letter:
        return PdfPageFormat.letter;
    }
  }
}
