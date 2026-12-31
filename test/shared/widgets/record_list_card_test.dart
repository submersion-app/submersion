import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/shared/widgets/record_list_card.dart';

void main() {
  final dark = ColorScheme.fromSeed(
    seedColor: const Color(0xFF0077B6),
    brightness: Brightness.dark,
  );
  final light = ColorScheme.fromSeed(seedColor: const Color(0xFF0077B6));

  group('RecordCardColors', () {
    test('light text and cyan accent on a dark fill', () {
      final colors = RecordCardColors.forFill(dark, const Color(0xFF1A1A2E));
      expect(colors.primaryText, Colors.white);
      expect(colors.secondaryText, Colors.white70);
      expect(colors.accent, Colors.cyan.shade200);
    });

    test('dark text and teal accent on a light fill', () {
      final colors = RecordCardColors.forFill(dark, Colors.white);
      expect(colors.primaryText, Colors.black87);
      expect(colors.secondaryText, Colors.black54);
      expect(colors.accent, Colors.teal.shade800);
    });

    test('no fill reads the theme card as surfaceContainerHighest', () {
      expect(
        RecordCardColors.forFill(dark, null).primaryText,
        RecordCardColors.forFill(
          dark,
          dark.surfaceContainerHighest,
        ).primaryText,
      );
      expect(RecordCardColors.forFill(dark, null).primaryText, Colors.white);
      expect(RecordCardColors.forFill(light, null).primaryText, Colors.black87);
    });
  });

  test('the selection fill is primaryContainer at half opacity', () {
    expect(
      recordCardSelectionFill(dark),
      dark.primaryContainer.withValues(alpha: 0.5),
    );
  });
}
