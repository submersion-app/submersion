import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/theme/full_themes/tropical_theme.dart';
import 'package:submersion/core/theme/linux_emoji_font_fallback.dart';

List<TextStyle> _styles(TextTheme theme) => <TextStyle?>[
  theme.displayLarge,
  theme.displayMedium,
  theme.displaySmall,
  theme.headlineLarge,
  theme.headlineMedium,
  theme.headlineSmall,
  theme.titleLarge,
  theme.titleMedium,
  theme.titleSmall,
  theme.bodyLarge,
  theme.bodyMedium,
  theme.bodySmall,
  theme.labelLarge,
  theme.labelMedium,
  theme.labelSmall,
].whereType<TextStyle>().toList();

void main() {
  // The theme Flutter builds for a Linux desktop: its Material typography
  // names DejaVu Sans as an explicit fallback, which carries monochrome
  // emoticon glyphs and so wins over the system's colour emoji font.
  final linuxTheme = ThemeData(platform: TargetPlatform.linux);

  group('withLinuxEmojiFallback', () {
    test('Flutter Linux typography lists DejaVu Sans (the cause)', () {
      expect(
        linuxTheme.textTheme.bodyMedium!.fontFamilyFallback,
        contains('DejaVu Sans'),
      );
    });

    test('Linux desktop: every text style ends its fallback list before '
        'DejaVu Sans', () {
      final themed = withLinuxEmojiFallback(
        linuxTheme,
        platform: TargetPlatform.linux,
        isWeb: false,
      );
      final styles = [
        ..._styles(themed.textTheme),
        ..._styles(themed.primaryTextTheme),
        ..._styles(themed.typography.black),
        ..._styles(themed.typography.white),
      ];
      expect(styles, isNotEmpty);
      for (final style in styles) {
        expect(style.fontFamilyFallback, linuxTextFontFallback);
      }
      expect(linuxTextFontFallback, isNot(contains('DejaVu Sans')));
      expect(linuxTextFontFallback, isNot(contains('Liberation Sans')));
      expect(linuxTextFontFallback, isNot(contains('Arial')));
    });

    test('Linux desktop: keeps the primary font family of each style', () {
      final themed = withLinuxEmojiFallback(
        tropicalLight,
        platform: TargetPlatform.linux,
        isWeb: false,
      );
      expect(
        themed.textTheme.bodyMedium!.fontFamily,
        tropicalLight.textTheme.bodyMedium!.fontFamily,
      );
      expect(
        themed.textTheme.bodyMedium!.fontSize,
        tropicalLight.textTheme.bodyMedium!.fontSize,
      );
    });

    test('Linux desktop: leaves the rest of the theme alone', () {
      final themed = withLinuxEmojiFallback(
        linuxTheme,
        platform: TargetPlatform.linux,
        isWeb: false,
      );
      expect(themed.colorScheme, linuxTheme.colorScheme);
      expect(themed.snackBarTheme, linuxTheme.snackBarTheme);
    });

    for (final platform in TargetPlatform.values.where(
      (p) => p != TargetPlatform.linux,
    )) {
      test('${platform.name}: returns the theme unchanged', () {
        final theme = ThemeData(platform: platform);
        expect(
          withLinuxEmojiFallback(theme, platform: platform, isWeb: false),
          same(theme),
        );
      });
    }

    for (final platform in TargetPlatform.values) {
      test('web on ${platform.name}: returns the theme unchanged', () {
        final theme = ThemeData(platform: platform);
        expect(
          withLinuxEmojiFallback(theme, platform: platform, isWeb: true),
          same(theme),
        );
      });
    }
  });
}
