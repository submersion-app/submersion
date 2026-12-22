import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/dive_detail_sections.dart';
import 'package:submersion/core/deco/entities/cns_calculation_method.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

void main() {
  group('AppSettings cnsCalculationMethod', () {
    test('defaults to shearwater', () {
      const settings = AppSettings();
      expect(settings.cnsCalculationMethod, CnsCalculationMethod.shearwater);
    });

    test('copyWith updates cnsCalculationMethod', () {
      const settings = AppSettings();
      final updated = settings.copyWith(
        cnsCalculationMethod: CnsCalculationMethod.subsurface,
      );
      expect(updated.cnsCalculationMethod, CnsCalculationMethod.subsurface);
    });

    test('copyWith preserves cnsCalculationMethod when not specified', () {
      const settings = AppSettings(
        cnsCalculationMethod: CnsCalculationMethod.classic,
      );
      final updated = settings.copyWith(themePresetId: 'dark');
      expect(updated.cnsCalculationMethod, CnsCalculationMethod.classic);
    });
  });

  group('AppSettings defaultTankPreset', () {
    test('has al80 as default', () {
      const settings = AppSettings();
      expect(settings.defaultTankPreset, 'al80');
    });

    test('has applyDefaultTankToImports false as default', () {
      const settings = AppSettings();
      expect(settings.applyDefaultTankToImports, false);
    });

    test('copyWith updates defaultTankPreset', () {
      const settings = AppSettings();
      final updated = settings.copyWith(defaultTankPreset: 'hp100');
      expect(updated.defaultTankPreset, 'hp100');
    });

    test('copyWith updates applyDefaultTankToImports', () {
      const settings = AppSettings();
      final updated = settings.copyWith(applyDefaultTankToImports: true);
      expect(updated.applyDefaultTankToImports, true);
    });

    // Issue #5569: on by default, so nothing changes until a diver turns
    // the suggestion off.
    test('has suggestRegulatorFromLastDive true as default', () {
      const settings = AppSettings();
      expect(settings.suggestRegulatorFromLastDive, true);
    });

    test('copyWith updates suggestRegulatorFromLastDive', () {
      const settings = AppSettings();
      final updated = settings.copyWith(suggestRegulatorFromLastDive: false);
      expect(updated.suggestRegulatorFromLastDive, false);
      expect(
        updated
            .copyWith(defaultTankPreset: 'hp100')
            .suggestRegulatorFromLastDive,
        false,
      );
    });

    test('copyWith can clear defaultTankPreset', () {
      const settings = AppSettings(defaultTankPreset: 'hp100');
      final updated = settings.copyWith(clearDefaultTankPreset: true);
      expect(updated.defaultTankPreset, null);
    });
  });

  group('AppSettings defaultShowGasTimeline', () {
    test('defaults to false', () {
      const settings = AppSettings();
      expect(settings.defaultShowGasTimeline, isFalse);
    });

    test('copyWith updates defaultShowGasTimeline', () {
      const settings = AppSettings();
      final updated = settings.copyWith(defaultShowGasTimeline: true);
      expect(updated.defaultShowGasTimeline, isTrue);
    });

    test('copyWith preserves defaultShowGasTimeline when not specified', () {
      const settings = AppSettings(defaultShowGasTimeline: true);
      final updated = settings.copyWith(themePresetId: 'dark');
      expect(updated.defaultShowGasTimeline, isTrue);
    });
  });

  group('AppSettings diveDetailSections', () {
    test('defaults to every section as it starts', () {
      const settings = AppSettings();
      expect(
        settings.diveDetailSections.length,
        DiveDetailSectionId.values.length,
      );
      expect(
        settings.diveDetailSections.every(
          (s) => s.visible == s.id.visibleByDefault,
        ),
        true,
      );
    });

    test('copyWith updates diveDetailSections', () {
      const settings = AppSettings();
      final custom = [
        const DiveDetailSectionConfig(
          id: DiveDetailSectionId.tanks,
          visible: true,
        ),
        const DiveDetailSectionConfig(
          id: DiveDetailSectionId.decoStatus,
          visible: false,
        ),
      ];
      final updated = settings.copyWith(diveDetailSections: custom);
      expect(updated.diveDetailSections.length, 2);
      expect(updated.diveDetailSections[0].id, DiveDetailSectionId.tanks);
    });

    test('copyWith can clear diveDetailSections to defaults', () {
      const settings = AppSettings(
        diveDetailSections: [
          DiveDetailSectionConfig(
            id: DiveDetailSectionId.tanks,
            visible: false,
          ),
        ],
      );
      final updated = settings.copyWith(clearDiveDetailSections: true);
      expect(
        updated.diveDetailSections.length,
        DiveDetailSectionId.values.length,
      );
      expect(
        updated.diveDetailSections.every(
          (s) => s.visible == s.id.visibleByDefault,
        ),
        true,
      );
    });

    test('copyWith preserves diveDetailSections when not specified', () {
      final custom = [
        const DiveDetailSectionConfig(
          id: DiveDetailSectionId.tanks,
          visible: false,
        ),
        const DiveDetailSectionConfig(
          id: DiveDetailSectionId.notes,
          visible: true,
        ),
      ];
      final settings = AppSettings(diveDetailSections: custom);
      final updated = settings.copyWith(themePresetId: 'dark');
      expect(updated.diveDetailSections.length, 2);
      expect(updated.diveDetailSections[0].id, DiveDetailSectionId.tanks);
      expect(updated.diveDetailSections[0].visible, false);
    });

    test('default sections match DiveDetailSectionConfig.defaultSections', () {
      const settings = AppSettings();
      expect(
        settings.diveDetailSections.length,
        DiveDetailSectionConfig.defaultSections.length,
      );
      for (var i = 0; i < settings.diveDetailSections.length; i++) {
        expect(
          settings.diveDetailSections[i].id,
          DiveDetailSectionConfig.defaultSections[i].id,
        );
      }
    });

    test(
      'clearDiveDetailSections takes precedence over diveDetailSections',
      () {
        final custom = [
          const DiveDetailSectionConfig(
            id: DiveDetailSectionId.tanks,
            visible: false,
          ),
        ];
        final settings = AppSettings(diveDetailSections: custom);
        final updated = settings.copyWith(
          diveDetailSections: custom,
          clearDiveDetailSections: true,
        );
        // Clear flag wins — should be defaults, not the custom list
        expect(
          updated.diveDetailSections.length,
          DiveDetailSectionId.values.length,
        );
        expect(
          updated.diveDetailSections.every(
            (s) => s.visible == s.id.visibleByDefault,
          ),
          true,
        );
      },
    );

    test('sequential copyWith operations are independent', () {
      const settings = AppSettings();
      final custom = [
        const DiveDetailSectionConfig(
          id: DiveDetailSectionId.tanks,
          visible: false,
        ),
      ];
      // First copyWith changes sections
      final step1 = settings.copyWith(diveDetailSections: custom);
      // Second copyWith changes theme but not sections
      final step2 = step1.copyWith(themePresetId: 'deep');
      // Sections should be preserved from step1
      expect(step2.diveDetailSections.length, 1);
      expect(step2.diveDetailSections[0].id, DiveDetailSectionId.tanks);
      expect(step2.themePresetId, 'deep');
    });

    test('copyWith with empty list results in empty list', () {
      const settings = AppSettings();
      final updated = settings.copyWith(
        diveDetailSections: <DiveDetailSectionConfig>[],
      );
      expect(updated.diveDetailSections.isEmpty, true);
    });

    test('constructor with custom sections preserves them', () {
      const custom = [
        DiveDetailSectionConfig(id: DiveDetailSectionId.notes, visible: false),
        DiveDetailSectionConfig(id: DiveDetailSectionId.media, visible: true),
      ];
      const settings = AppSettings(diveDetailSections: custom);
      expect(settings.diveDetailSections.length, 2);
      expect(settings.diveDetailSections[0].id, DiveDetailSectionId.notes);
      expect(settings.diveDetailSections[0].visible, false);
      expect(settings.diveDetailSections[1].id, DiveDetailSectionId.media);
      expect(settings.diveDetailSections[1].visible, true);
    });
  });

  group('AppSettings autoTagImports', () {
    test('has true as default', () {
      const settings = AppSettings();
      expect(settings.autoTagImports, true);
    });

    test('copyWith updates autoTagImports', () {
      const settings = AppSettings();
      final updated = settings.copyWith(autoTagImports: false);
      expect(updated.autoTagImports, false);
    });

    test('copyWith without the field preserves the current value', () {
      const settings = AppSettings(autoTagImports: false);
      final updated = settings.copyWith(themePresetId: 'dark');
      expect(updated.autoTagImports, false);
    });
  });
}
