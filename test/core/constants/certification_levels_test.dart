import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/certification_levels.dart';
import 'package:submersion/core/constants/enums.dart';

void main() {
  group('CertificationLevelCatalog.levelsFor', () {
    test('every agency and null yields a non-empty, duplicate-free list '
        'ending in other', () {
      final agencies = <CertificationAgency?>[
        ...CertificationAgency.values,
        null,
      ];
      for (final agency in agencies) {
        final levels = CertificationLevelCatalog.levelsFor(agency);
        expect(levels, isNotEmpty, reason: 'agency=$agency');
        expect(levels.last, CertificationLevel.other, reason: 'agency=$agency');
        expect(
          levels.toSet().length,
          levels.length,
          reason: 'agency=$agency has duplicates',
        );
      }
    });

    test('display names within each agency list are unique', () {
      final agencies = <CertificationAgency?>[
        ...CertificationAgency.values,
        null,
      ];
      for (final agency in agencies) {
        final names = CertificationLevelCatalog.levelsFor(
          agency,
        ).map((l) => l.displayName).toList();
        expect(
          names.toSet().length,
          names.length,
          reason: 'agency=$agency has duplicate display names',
        );
      }
    });

    test(
      'CMAS ladder is exactly the nine grades from issue #546, in order',
      () {
        final levels = CertificationLevelCatalog.levelsFor(
          CertificationAgency.cmas,
        );
        expect(levels.sublist(0, 9), const [
          CertificationLevel.cmas1StarDiver,
          CertificationLevel.cmas2StarDiver,
          CertificationLevel.cmas3StarDiver,
          CertificationLevel.cmas4StarDiver,
          CertificationLevel.cmas3StarDiverAssistantInstructor,
          CertificationLevel.cmas4StarDiverAssistantInstructor,
          CertificationLevel.cmas1StarInstructor,
          CertificationLevel.cmas2StarInstructor,
          CertificationLevel.cmas3StarInstructor,
        ]);
        // Generic recreational ladder is excluded for CMAS...
        expect(levels, isNot(contains(CertificationLevel.advancedOpenWater)));
        // ...but shared specialties remain available.
        expect(levels, contains(CertificationLevel.nitrox));
      },
    );

    test('tech agency ladder/specialty overlap is deduplicated (IANTD)', () {
      // IANTD and PSAI stay on the shared generic tech ladder (issue #3072
      // gave TDI its own structure; IANTD/PSAI are untouched).
      final levels = CertificationLevelCatalog.levelsFor(
        CertificationAgency.iantd,
      );
      expect(levels.where((l) => l == CertificationLevel.nitrox).length, 1);
      // Ladder order wins: nitrox appears first, not in specialty position.
      expect(levels.first, CertificationLevel.nitrox);
    });

    test('TDI ladder/specialty overlap has none, each level appears once '
        '(issue #3072)', () {
      final levels = CertificationLevelCatalog.levelsFor(
        CertificationAgency.tdi,
      );
      expect(levels.toSet().length, levels.length);
      expect(levels.first, CertificationLevel.tdiNitroxDiver);
    });

    test('IART ladder/specialty overlap has none, each level appears once '
        '(issue #3357)', () {
      final levels = CertificationLevelCatalog.levelsFor(
        CertificationAgency.iart,
      );
      expect(levels.toSet().length, levels.length);
      expect(levels.first, CertificationLevel.iartOpenWaterNitroxDiver);
    });

    test('VDST has its own DTSA ladder in rank order, each level once '
        '(issue #5735)', () {
      expect(CertificationLevelCatalog.ladderFor(CertificationAgency.vdst), [
        CertificationLevel.vdstGrundtauchschein,
        CertificationLevel.vdstBasic,
        CertificationLevel.vdstDtsa1,
        CertificationLevel.vdstDtsa2,
        CertificationLevel.vdstDtsa3,
        CertificationLevel.vdstDtsa4,
        CertificationLevel.vdstAssistantInstructor,
        CertificationLevel.vdstTl1,
        CertificationLevel.vdstTl2,
        CertificationLevel.vdstTl3,
        CertificationLevel.vdstTl4,
      ]);
      final levels = CertificationLevelCatalog.levelsFor(
        CertificationAgency.vdst,
      );
      expect(levels.toSet().length, levels.length);
      expect(levels, isNot(contains(CertificationLevel.cmas1StarDiver)));
    });

    test('a CMAS star on a VDST card saved before ranks as the VDST rung it '
        'stood for (issue #5735)', () {
      int rank(CertificationAgency a, CertificationLevel l) =>
          CertificationLevelCatalog.ladderRank(a, l);
      const vdst = CertificationAgency.vdst;
      expect(
        rank(vdst, CertificationLevel.cmas3StarDiver),
        rank(vdst, CertificationLevel.vdstDtsa3),
      );
      expect(
        rank(vdst, CertificationLevel.cmas1StarDiver),
        rank(vdst, CertificationLevel.vdstDtsa1),
      );
      expect(
        rank(vdst, CertificationLevel.cmas2StarInstructor),
        rank(vdst, CertificationLevel.vdstTl2),
      );
      expect(
        rank(vdst, CertificationLevel.cmas3StarDiverAssistantInstructor),
        rank(vdst, CertificationLevel.vdstAssistantInstructor),
      );
      // A VDST CMAS*** card outranks Open Water elsewhere, as it did before.
      expect(
        rank(vdst, CertificationLevel.cmas3StarDiver),
        greaterThan(
          rank(CertificationAgency.padi, CertificationLevel.openWater),
        ),
      );
      // The fallback is VDST's only: a level off any other ladder is -1.
      expect(rank(vdst, CertificationLevel.nitrox), -1);
      expect(
        rank(CertificationAgency.padi, CertificationLevel.cmas3StarDiver),
        -1,
      );
      expect(
        rank(CertificationAgency.cmas, CertificationLevel.cmas3StarDiver),
        2,
      );
    });

    test('VDST display names are the GDL names', () {
      expect(CertificationLevel.vdstDtsa1.displayName, 'GDL 1★ Sports Diver');
      expect(CertificationLevel.vdstTl3.displayName, 'GDL Instructor Trainer');
      expect(
        CertificationLevel.vdstTecBasic.displayName,
        'GDL Technical Skills Diver',
      );
      expect(
        CertificationLevel.vdstGasBlender1.displayName,
        'GDL 1★ Gas Blender',
      );
      expect(
        CertificationLevel.vdstNitrox1.displayName,
        'GDL Basic Nitrox Diver',
      );
      expect(
        CertificationLevel.vdstCurrentDiving.displayName,
        'GDL Seawater Drift Diver',
      );
      expect(
        CertificationLevel.vdstNormoxicTrimixInstructor.displayName,
        'GDL Normoxic Trimix Instructor',
      );
    });

    test('every VDST level shows a GDL name, never an old DTSA or German '
        'course name', () {
      final vdst = CertificationLevel.values.where(
        (l) => l.name.startsWith('vdst'),
      );
      for (final level in vdst) {
        expect(level.displayName, startsWith('GDL'), reason: level.name);
      }
    });

    test('VDST instructor ratings are specialties, not ladder rungs '
        '(issue #5735)', () {
      final ladder = CertificationLevelCatalog.ladderFor(
        CertificationAgency.vdst,
      );
      final specialties = CertificationLevelCatalog.specialtiesFor(
        CertificationAgency.vdst,
      );
      for (final level in const [
        CertificationLevel.vdstChildrenDivingInstructor,
        CertificationLevel.vdstNitroxInstructorTrainer,
        CertificationLevel.vdstCcrAdvancedTrimixInstructorTrainer,
        CertificationLevel.vdstMedicalInstructor,
        CertificationLevel.vdstPhotoInstructor3,
        CertificationLevel.vdstEnvironmentalInstructor2,
      ]) {
        expect(ladder, isNot(contains(level)), reason: level.name);
        expect(specialties, contains(level), reason: level.name);
      }
    });

    test('ensure appends an out-of-catalog level before other', () {
      final levels = CertificationLevelCatalog.levelsFor(
        CertificationAgency.cmas,
        ensure: CertificationLevel.advancedOpenWater,
      );
      expect(levels, contains(CertificationLevel.advancedOpenWater));
      expect(levels.last, CertificationLevel.other);
    });

    test('ensure of an in-catalog level does not duplicate it', () {
      final levels = CertificationLevelCatalog.levelsFor(
        CertificationAgency.cmas,
        ensure: CertificationLevel.cmas2StarDiver,
      );
      expect(
        levels.where((l) => l == CertificationLevel.cmas2StarDiver).length,
        1,
      );
    });

    test('null agency offers the full generic list', () {
      final levels = CertificationLevelCatalog.levelsFor(null);
      expect(levels, contains(CertificationLevel.openWater));
      expect(levels, contains(CertificationLevel.advancedOpenWater));
      expect(levels, contains(CertificationLevel.courseDirector));
      expect(levels, contains(CertificationLevel.nitrox));
      expect(levels, isNot(contains(CertificationLevel.cmas1StarDiver)));
    });
  });

  group('CertificationLevelCatalog.specialtiesFor', () {
    test('excludes specialties already on the agency ladder (IANTD)', () {
      // The shared tech ladder (IANTD/PSAI) contains nitrox, cavern and cave.
      final specialties = CertificationLevelCatalog.specialtiesFor(
        CertificationAgency.iantd,
      );
      expect(specialties, isNot(contains(CertificationLevel.nitrox)));
      expect(specialties, isNot(contains(CertificationLevel.cave)));
      expect(specialties, contains(CertificationLevel.wreck));
    });

    test('TDI specialties are its own Rebreather/Service/Overhead courses, '
        'not the shared cross-agency pool (issue #3072)', () {
      final specialties = CertificationLevelCatalog.specialtiesFor(
        CertificationAgency.tdi,
      );
      expect(specialties, contains(CertificationLevel.tdiFullCaveDiver));
      expect(specialties, contains(CertificationLevel.tdiAirDiluentCcrDiver));
      expect(specialties, isNot(contains(CertificationLevel.wreck)));
      expect(specialties, isNot(contains(CertificationLevel.nitrox)));
    });

    test('IART specialties are its own Rebreather/Service/Overhead/'
        'Professional courses, not the shared cross-agency pool '
        '(issue #3357)', () {
      final specialties = CertificationLevelCatalog.specialtiesFor(
        CertificationAgency.iart,
      );
      expect(specialties, contains(CertificationLevel.iartFullCave));
      expect(specialties, contains(CertificationLevel.iartRebreatherLevel1));
      expect(specialties, isNot(contains(CertificationLevel.wreck)));
      expect(specialties, isNot(contains(CertificationLevel.nitrox)));
    });

    test('VDST specialties are its own gas, rebreather and specialty '
        'courses, not the shared cross-agency pool (issue #5735)', () {
      final specialties = CertificationLevelCatalog.specialtiesFor(
        CertificationAgency.vdst,
      );
      expect(specialties, hasLength(51));
      expect(specialties, contains(CertificationLevel.vdstNitrox1));
      expect(specialties, contains(CertificationLevel.vdstCcrBasic));
      expect(specialties, contains(CertificationLevel.vdstIceDiving));
      expect(specialties, isNot(contains(CertificationLevel.nitrox)));
      expect(specialties, isNot(contains(CertificationLevel.wreck)));
    });

    test('returns the full specialty set for a ladder with no overlap', () {
      expect(
        CertificationLevelCatalog.specialtiesFor(CertificationAgency.padi),
        CertificationLevelCatalog.specialties,
      );
    });

    for (final agency in [...CertificationAgency.values, null]) {
      test('ladder + specialties + other reproduces levelsFor '
          '(${agency?.name ?? 'null'})', () {
        expect([
          ...CertificationLevelCatalog.ladderFor(agency),
          ...CertificationLevelCatalog.specialtiesFor(agency),
          CertificationLevel.other,
        ], CertificationLevelCatalog.levelsFor(agency));
      });
    }
  });

  group('ACUC and DAN (issue #690)', () {
    test('ACUC ladder is its own progression in rank order', () {
      expect(CertificationLevelCatalog.ladderFor(CertificationAgency.acuc), [
        CertificationLevel.acucScubaDiver,
        CertificationLevel.openWater,
        CertificationLevel.acucAdvancedDiver,
        CertificationLevel.acucRescueLeader,
        CertificationLevel.masterDiver,
        CertificationLevel.acucUnderwaterGuide,
        CertificationLevel.acucTeachingAssistant,
        CertificationLevel.acucOpenWaterInstructor,
        CertificationLevel.acucAdvancedInstructor,
        CertificationLevel.acucInstructorTrainer,
        CertificationLevel.acucInstructorTrainerEvaluator,
      ]);
    });

    test('ACUC offers the shared diving specialties', () {
      expect(
        CertificationLevelCatalog.specialtiesFor(CertificationAgency.acuc),
        CertificationLevelCatalog.specialties,
      );
    });

    test('DAN ladder holds first-aid credentials, never diver grades', () {
      expect(CertificationLevelCatalog.ladderFor(CertificationAgency.dan), [
        CertificationLevel.danBls,
        CertificationLevel.danEmergencyOxygen,
        CertificationLevel.danDfaPro,
        CertificationLevel.danDemp,
        CertificationLevel.danInstructor,
        CertificationLevel.danInstructorTrainer,
      ]);
      final offered = CertificationLevelCatalog.levelsFor(
        CertificationAgency.dan,
      );
      expect(offered, isNot(contains(CertificationLevel.openWater)));
      expect(offered, isNot(contains(CertificationLevel.trimix)));
    });

    test('DAN specialties replace the diving specialties', () {
      expect(
        CertificationLevelCatalog.specialtiesFor(CertificationAgency.dan),
        [
          CertificationLevel.danAdvancedOxygen,
          CertificationLevel.danNeurologicalAssessment,
          CertificationLevel.danMarineLifeInjuries,
        ],
      );
    });
  });

  group('Master Instructor rung (issue #3194)', () {
    // The professional tail of a ladder: everything from Instructor up.
    List<CertificationLevel> proTail(CertificationAgency agency) {
      final ladder = CertificationLevelCatalog.ladderFor(agency);
      return ladder.sublist(ladder.indexOf(CertificationLevel.instructor));
    }

    test('PADI ranks Master Instructor between Instructor and Course '
        'Director', () {
      expect(proTail(CertificationAgency.padi), const [
        CertificationLevel.instructor,
        CertificationLevel.masterInstructor,
        CertificationLevel.courseDirector,
      ]);
    });

    test('SDI ranks Master Instructor between Instructor and Course '
        'Director', () {
      expect(proTail(CertificationAgency.sdi), const [
        CertificationLevel.instructor,
        CertificationLevel.masterInstructor,
        CertificationLevel.courseDirector,
      ]);
    });

    test('NAUI keeps its own ladder, with no Master Instructor', () {
      expect(proTail(CertificationAgency.naui), const [
        CertificationLevel.instructor,
        CertificationLevel.courseDirector,
      ]);
    });
  });

  group('fromId', () {
    test('returns the built-in for its enum name and null otherwise', () {
      expect(CertificationAgency.fromId('acuc'), CertificationAgency.acuc);
      expect(CertificationAgency.fromId('3f1c-uuid'), isNull);
      expect(CertificationAgency.fromId(null), isNull);
      expect(CertificationLevel.fromId('danDemp'), CertificationLevel.danDemp);
      expect(CertificationLevel.fromId('Open Water'), isNull);
    });
  });

  group('borrowed ladders (issue #1648)', () {
    List<CertificationLevel> ladder(CertificationAgency a) =>
        CertificationLevelCatalog.ladderFor(a);

    test('a CMAS federation borrows the CMAS star ladder', () {
      expect(
        ladder(CertificationAgency.susv),
        ladder(CertificationAgency.cmas),
      );
    });

    test('VDST no longer borrows it: it has its own (issue #5735)', () {
      expect(
        ladder(CertificationAgency.vdst),
        isNot(ladder(CertificationAgency.cmas)),
      );
      expect(
        ladder(CertificationAgency.vdst).first,
        CertificationLevel.vdstGrundtauchschein,
      );
    });

    test('a technical-only agency borrows the tech ladder', () {
      expect(
        ladder(CertificationAgency.utd),
        ladder(CertificationAgency.iantd),
      );
    });

    test('anything else borrows the recreational ladder', () {
      expect(
        ladder(CertificationAgency.nase),
        ladder(CertificationAgency.padi),
      );
      expect(ladder(CertificationAgency.hsa), ladder(CertificationAgency.padi));
      expect(
        ladder(CertificationAgency.dsat),
        ladder(CertificationAgency.padi),
      );
    });

    test('agencies with their own ladder keep it', () {
      expect(
        ladder(CertificationAgency.ffessm),
        contains(CertificationLevel.ffessmN1),
      );
      expect(
        ladder(CertificationAgency.gue),
        isNot(ladder(CertificationAgency.iantd)),
      );
    });
  });
}
