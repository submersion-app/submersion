import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/certification_levels.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/certification_agencies/presentation/vdst_course_category.dart';

void main() {
  group('vdstCourseCategoryOf', () {
    test("every one of VDST's specialties has a category", () {
      for (final level in CertificationLevelCatalog.specialtiesFor(
        CertificationAgency.vdst,
      )) {
        expect(
          vdstCourseCategoryOf(level),
          isNotNull,
          reason: '${level.name} has no VDST course category',
        );
      }
    });

    test('the DTSA ladder has no category: it stays Progression', () {
      for (final level in CertificationLevelCatalog.ladderFor(
        CertificationAgency.vdst,
      )) {
        expect(vdstCourseCategoryOf(level), isNull, reason: level.name);
      }
    });

    test('a level from another agency has no VDST category', () {
      expect(vdstCourseCategoryOf(CertificationLevel.nitrox), isNull);
      expect(vdstCourseCategoryOf(CertificationLevel.iartCavern), isNull);
    });

    test('categorizes a representative course from each category', () {
      expect(
        vdstCourseCategoryOf(CertificationLevel.vdstTrimix1),
        VdstCourseCategory.gasAndTec,
      );
      expect(
        vdstCourseCategoryOf(CertificationLevel.vdstSidemount),
        VdstCourseCategory.gasAndTec,
      );
      expect(
        vdstCourseCategoryOf(CertificationLevel.vdstCcrRec),
        VdstCourseCategory.rebreather,
      );
      expect(
        vdstCourseCategoryOf(CertificationLevel.vdstIceDiving),
        VdstCourseCategory.specialtyCourses,
      );
      expect(
        vdstCourseCategoryOf(CertificationLevel.vdstSndInstructor),
        VdstCourseCategory.instructorRatings,
      );
    });

    test('every instructor-level VDST specialty is an instructor rating, and '
        'every rating is an instructor level', () {
      for (final level in CertificationLevelCatalog.specialtiesFor(
        CertificationAgency.vdst,
      )) {
        final isRating =
            vdstCourseCategoryOf(level) == VdstCourseCategory.instructorRatings;
        expect(level.isInstructorLevel, isRating, reason: level.name);
      }
    });
  });
}
