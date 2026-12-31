import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/certification_enums.dart';
import 'package:submersion/core/theme/backdrop_color.dart';
import 'package:submersion/core/theme/full_themes/console_theme.dart';
import 'package:submersion/core/theme/full_themes/deep_theme.dart';
import 'package:submersion/core/theme/full_themes/minimalist_theme.dart';
import 'package:submersion/core/theme/full_themes/submersion_theme.dart';
import 'package:submersion/core/theme/full_themes/tropical_theme.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_with_dive_count.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_list_tile.dart';

import '../../../../helpers/contrast_ratio.dart';
import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

/// Issue #5809: the certification chip drew its icon in the agency's brand
/// colour on every theme, and the built-in agencies are dark navies, greens
/// and purples that read at 1.1 to 2.2:1 on a dark card.
final _presets = <String, ThemeData>{
  'submersion light': submersionLight,
  'submersion dark': submersionDark,
  'deep light': deepLight,
  'deep dark': deepDark,
  'minimalist light': minimalistLight,
  'minimalist dark': minimalistDark,
  'console light': consoleLight,
  'console dark': consoleDark,
  'tropical light': tropicalLight,
  'tropical dark': tropicalDark,
};

BuddyWithDiveCount _entry(CertificationAgency agency) => BuddyWithDiveCount(
  buddy: Buddy(
    id: 'b1',
    name: 'Chris',
    certificationLevel: 'Open Water',
    certificationAgency: agency.name,
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 1, 1),
  ),
  diveCount: 3,
  lastDiveAt: DateTime(2026, 3, 5),
);

Future<void> _pump(
  WidgetTester tester,
  ThemeData theme,
  CertificationAgency agency, {
  bool isSelected = false,
  bool isChecked = false,
}) async {
  await tester.pumpWidget(
    testApp(
      overrides: await getBaseOverrides(),
      locale: const Locale('en'),
      child: Theme(
        data: theme,
        child: BuddyListTile(
          entry: _entry(agency),
          isSelected: isSelected,
          isChecked: isChecked,
          isSelectionMode: isChecked,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// The chip's icon against the chip's own fill, with that translucent fill
/// composited over the card the chip sits on.
double _iconContrast(WidgetTester tester) {
  final iconFinder = find.byIcon(Icons.card_membership);
  final icon = tester.widget<Icon>(iconFinder);
  final box = tester.widget<DecoratedBox>(
    find.ancestor(of: iconFinder, matching: find.byType(DecoratedBox)).first,
  );
  final fill = (box.decoration as BoxDecoration).color!;
  final backdrop = backdropColorOf(tester.element(iconFinder));
  return contrastRatio(icon.color!, Color.alphaBlend(fill, backdrop));
}

const _agencies = [
  CertificationAgency.padi,
  CertificationAgency.ssi,
  CertificationAgency.naui,
  CertificationAgency.tdi,
  CertificationAgency.iantd,
  CertificationAgency.gue,
  CertificationAgency.raid,
];

void main() {
  for (final MapEntry(key: name, value: theme) in _presets.entries) {
    testWidgets('$name: the certification icon clears 4.5:1 for every '
        'built-in agency', (tester) async {
      for (final agency in _agencies) {
        await _pump(tester, theme, agency);
        expect(
          _iconContrast(tester),
          greaterThanOrEqualTo(4.5),
          reason: '${agency.name} on $name',
        );
      }
    });
  }

  // A selected or checked row tints its card with primaryContainer, so the
  // icon is checked against that tint rather than the plain card.
  for (final (label, selected, checked) in [
    ('selected', true, false),
    ('checked', false, true),
  ]) {
    testWidgets('submersion dark: the icon clears 4.5:1 on a $label row', (
      tester,
    ) async {
      for (final agency in _agencies) {
        await _pump(
          tester,
          submersionDark,
          agency,
          isSelected: selected,
          isChecked: checked,
        );
        expect(
          _iconContrast(tester),
          greaterThanOrEqualTo(4.5),
          reason: '${agency.name} on a $label row',
        );
      }
    });
  }

  testWidgets('a brand colour that already reads keeps its exact value', (
    tester,
  ) async {
    await _pump(tester, submersionLight, CertificationAgency.padi);
    final icon = tester.widget<Icon>(find.byIcon(Icons.card_membership));
    expect(icon.color, CertificationAgency.padi.primaryColor);
  });

  testWidgets('a dark brand colour on a dark card keeps its hue', (
    tester,
  ) async {
    await _pump(tester, submersionDark, CertificationAgency.padi);
    final icon = tester.widget<Icon>(find.byIcon(Icons.card_membership));
    final shown = HSLColor.fromColor(icon.color!);
    final brand = HSLColor.fromColor(CertificationAgency.padi.primaryColor);
    expect(shown.hue, closeTo(brand.hue, 1));
    expect(shown.saturation, closeTo(brand.saturation, 0.01));
    expect(shown.lightness, greaterThan(brand.lightness));
  });
}
