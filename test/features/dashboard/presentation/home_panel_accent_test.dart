import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/theme/app_theme_registry.dart';
import 'package:submersion/core/theme/contrast_ratio.dart';
import 'package:submersion/core/theme/feature_accent_colors.dart';
import 'package:submersion/features/dashboard/presentation/home_panel_accent.dart';

void main() {
  test(
    'every Home accent is at least 3:1 on the panel fill in every preset',
    () {
      for (final preset in AppThemeRegistry.presets) {
        for (final b in Brightness.values) {
          final theme = AppThemeRegistry.resolveTheme(preset, b);
          for (final key in HomeAccentKeys.all) {
            expect(
              contrastRatio(homeAccent(theme, key), homePanelFill(theme)),
              greaterThanOrEqualTo(3.0),
              reason: '${preset.id} ${b.name} $key',
            );
          }
        }
      }
    },
  );

  test('an accent comes from the feature palette', () {
    final theme = AppThemeRegistry.resolveTheme(
      AppThemeRegistry.presets.first,
      Brightness.light,
    );
    expect(
      homeAccent(theme, HomeAccentKeys.equipment),
      FeatureAccentColors.resolve(theme).of('equipment'),
    );
  });

  test('an unknown key falls back to the primary colour', () {
    final theme = AppThemeRegistry.resolveTheme(
      AppThemeRegistry.presets.first,
      Brightness.dark,
    );
    expect(homeAccent(theme, 'no-such-area'), theme.colorScheme.primary);
  });

  test('the panel fill is the low container colour', () {
    final theme = AppThemeRegistry.resolveTheme(
      AppThemeRegistry.presets.first,
      Brightness.light,
    );
    expect(homePanelFill(theme), theme.colorScheme.surfaceContainerLow);
  });

  test('every key is listed once', () {
    expect(HomeAccentKeys.all.toSet().length, HomeAccentKeys.all.length);
    expect(HomeAccentKeys.all, contains(HomeAccentKeys.dives));
    expect(HomeAccentKeys.all, contains(HomeAccentKeys.dashboard));
  });
}
