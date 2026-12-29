import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/certification_agencies/domain/certification_catalog.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The groups VDST's own courses beside the DTSA ladder fall into (issue
/// #5735): gas and tec, rebreather, the specialty courses (AK/SK) and the
/// instructor ratings of the Prüferordnung.
/// Display-only: it decides which header a VDST specialty renders under in
/// the certification dropdown and on the agency page, and has no bearing on
/// what is stored or on [CertificationLevelCatalog]'s ladder/specialty
/// split. The DTSA grades and the teaching track keep the usual Progression
/// group, so a diver's own VDST rung can still be dragged there. A level
/// not in [_categories] -- a ladder rung, a custom level, or `other` -- has
/// no category.
enum VdstCourseCategory {
  gasAndTec,
  rebreather,
  specialtyCourses,
  instructorRatings;

  String label(AppLocalizations l10n) => switch (this) {
    VdstCourseCategory.gasAndTec =>
      l10n.certifications_edit_group_vdstGasAndTec,
    VdstCourseCategory.rebreather =>
      l10n.certifications_edit_group_vdstRebreather,
    VdstCourseCategory.specialtyCourses =>
      l10n.certifications_edit_group_vdstSpecialtyCourses,
    VdstCourseCategory.instructorRatings =>
      l10n.certifications_edit_group_vdstInstructorRatings,
  };
}

const Map<CertificationLevel, VdstCourseCategory> _categories = {
  CertificationLevel.vdstNitrox1: VdstCourseCategory.gasAndTec,
  CertificationLevel.vdstNitrox2: VdstCourseCategory.gasAndTec,
  CertificationLevel.vdstNitrox3: VdstCourseCategory.gasAndTec,
  CertificationLevel.vdstTecBasic: VdstCourseCategory.gasAndTec,
  CertificationLevel.vdstTrimix1: VdstCourseCategory.gasAndTec,
  CertificationLevel.vdstTrimix2: VdstCourseCategory.gasAndTec,
  CertificationLevel.vdstGasBlender1: VdstCourseCategory.gasAndTec,
  CertificationLevel.vdstGasBlender2: VdstCourseCategory.gasAndTec,
  CertificationLevel.vdstSidemount: VdstCourseCategory.gasAndTec,
  CertificationLevel.vdstScrRec: VdstCourseCategory.rebreather,
  CertificationLevel.vdstCcrBasic: VdstCourseCategory.rebreather,
  CertificationLevel.vdstCcrRec: VdstCourseCategory.rebreather,
  CertificationLevel.vdstCcrNormoxicTrimix: VdstCourseCategory.rebreather,
  CertificationLevel.vdstCcrAdvancedTrimix: VdstCourseCategory.rebreather,
  CertificationLevel.vdstOrientation: VdstCourseCategory.specialtyCourses,
  CertificationLevel.vdstDiveSafetyRescue: VdstCourseCategory.specialtyCourses,
  CertificationLevel.vdstNightDiving: VdstCourseCategory.specialtyCourses,
  CertificationLevel.vdstDrysuit: VdstCourseCategory.specialtyCourses,
  CertificationLevel.vdstCurrentDiving: VdstCourseCategory.specialtyCourses,
  CertificationLevel.vdstWreck: VdstCourseCategory.specialtyCourses,
  CertificationLevel.vdstCavern: VdstCourseCategory.specialtyCourses,
  CertificationLevel.vdstIceDiving: VdstCourseCategory.specialtyCourses,
  CertificationLevel.vdstScooter: VdstCourseCategory.specialtyCourses,
  CertificationLevel.vdstGroupLeading: VdstCourseCategory.specialtyCourses,
  CertificationLevel.vdstDeepDiving: VdstCourseCategory.specialtyCourses,
  CertificationLevel.vdstChildrenDivingInstructor:
      VdstCourseCategory.instructorRatings,
  CertificationLevel.vdstSndInstructor: VdstCourseCategory.instructorRatings,
  CertificationLevel.vdstSidemountInstructor:
      VdstCourseCategory.instructorRatings,
  CertificationLevel.vdstBasicNitroxInstructor:
      VdstCourseCategory.instructorRatings,
  CertificationLevel.vdstAdvancedNitroxInstructor:
      VdstCourseCategory.instructorRatings,
  CertificationLevel.vdstNitroxInstructorTrainer:
      VdstCourseCategory.instructorRatings,
  CertificationLevel.vdstNormoxicTrimixInstructor:
      VdstCourseCategory.instructorRatings,
  CertificationLevel.vdstTrimixInstructor: VdstCourseCategory.instructorRatings,
  CertificationLevel.vdstTrimixInstructorTrainer:
      VdstCourseCategory.instructorRatings,
  CertificationLevel.vdstScrRecInstructor: VdstCourseCategory.instructorRatings,
  CertificationLevel.vdstCcrRecInstructor: VdstCourseCategory.instructorRatings,
  CertificationLevel.vdstCcrNormoxicTrimixInstructor:
      VdstCourseCategory.instructorRatings,
  CertificationLevel.vdstCcrAdvancedTrimixInstructor:
      VdstCourseCategory.instructorRatings,
  CertificationLevel.vdstScrRecInstructorTrainer:
      VdstCourseCategory.instructorRatings,
  CertificationLevel.vdstCcrRecInstructorTrainer:
      VdstCourseCategory.instructorRatings,
  CertificationLevel.vdstCcrNormoxicTrimixInstructorTrainer:
      VdstCourseCategory.instructorRatings,
  CertificationLevel.vdstCcrAdvancedTrimixInstructorTrainer:
      VdstCourseCategory.instructorRatings,
  CertificationLevel.vdstMedicalInstructor:
      VdstCourseCategory.instructorRatings,
  CertificationLevel.vdstPhotoInstructor1: VdstCourseCategory.instructorRatings,
  CertificationLevel.vdstPhotoInstructor2: VdstCourseCategory.instructorRatings,
  CertificationLevel.vdstPhotoInstructor3: VdstCourseCategory.instructorRatings,
  CertificationLevel.vdstVideoInstructor1: VdstCourseCategory.instructorRatings,
  CertificationLevel.vdstVideoInstructor2: VdstCourseCategory.instructorRatings,
  CertificationLevel.vdstVideoInstructor3: VdstCourseCategory.instructorRatings,
  CertificationLevel.vdstEnvironmentalInstructor1:
      VdstCourseCategory.instructorRatings,
  CertificationLevel.vdstEnvironmentalInstructor2:
      VdstCourseCategory.instructorRatings,
};

/// The VDST course category [level] belongs to, or null for anything else
/// (a ladder rung, a custom level, or `other`).
VdstCourseCategory? vdstCourseCategoryOf(CertificationLevel level) =>
    _categories[level];

/// Groups [entries] by VDST course category (issue #5735). [uncategorized]
/// holds everything with no category: a diver's own custom level under the
/// VDST agency, or a stored value from another catalog.
({
  Map<VdstCourseCategory, List<LevelEntry>> byCategory,
  List<LevelEntry> uncategorized,
})
groupLevelEntriesByVdstCategory(List<LevelEntry> entries) {
  final byCategory = <VdstCourseCategory, List<LevelEntry>>{};
  final uncategorized = <LevelEntry>[];
  for (final entry in entries) {
    final builtIn = entry.builtIn;
    final category = builtIn == null ? null : vdstCourseCategoryOf(builtIn);
    if (category == null) {
      uncategorized.add(entry);
    } else {
      (byCategory[category] ??= []).add(entry);
    }
  }
  return (byCategory: byCategory, uncategorized: uncategorized);
}

/// [groupLevelEntriesByVdstCategory] over the VDST agency's specialties.
/// The ladder is not grouped: it keeps the Progression section.
({
  Map<VdstCourseCategory, List<LevelEntry>> byCategory,
  List<LevelEntry> uncategorized,
})
groupVdstSpecialties(CertificationCatalog catalog) =>
    groupLevelEntriesByVdstCategory(
      catalog.specialtiesFor(CertificationAgency.vdst.name),
    );
