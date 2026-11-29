import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import 'site_marine_life_section_harness.dart';

/// Every species on the site's Marine life card opens its page, as Recorded
/// nearby always did: Spotted here and Expected species looked the same and
/// did nothing (issue #5172).
void main() {
  final l = AppLocalizationsEn();

  testWidgets('a spotted species opens its page and adds nothing', (
    tester,
  ) async {
    final repository = await pumpCard(
      tester,
      spotted: [
        spottedSummary('sp_blue_tang', 'Blue Tang', SpeciesCategory.fish),
      ],
      nearby: null,
    );

    await tester.tap(find.text('Blue Tang (1)'));
    await tester.pumpAndSettle();

    expect(find.text('SPECIES sp_blue_tang'), findsOneWidget);
    expect(repository.added, isEmpty);
  });

  testWidgets('an expected species opens its page and adds nothing', (
    tester,
  ) async {
    final repository = await pumpCard(
      tester,
      expected: [
        expectedEntry(
          'sp_octopus',
          'Common Octopus',
          SpeciesCategory.invertebrate,
        ),
      ],
      nearby: null,
    );

    await tester.tap(find.text('Common Octopus'));
    await tester.pumpAndSettle();

    expect(find.text('SPECIES sp_octopus'), findsOneWidget);
    expect(repository.added, isEmpty);
  });

  testWidgets('a spotted chip is one button, announced with its count', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpCard(
      tester,
      spotted: [
        spottedSummary('a', 'Blue Tang', SpeciesCategory.fish, count: 4),
      ],
      nearby: null,
    );

    final label = l.marineLife_siteSection_spottedCountSemantics(
      'Blue Tang',
      4,
    );
    expect(find.bySemanticsLabel(label), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel(label)),
      isSemantics(label: label, isButton: true, hasTapAction: true),
    );
    expect(find.bySemanticsLabel('Blue Tang (4)'), findsNothing);
    handle.dispose();
  });

  testWidgets('an expected chip is one button, announced by its name', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpCard(
      tester,
      expected: [
        expectedEntry(
          'sp_octopus',
          'Common Octopus',
          SpeciesCategory.invertebrate,
        ),
      ],
      nearby: null,
    );

    expect(find.bySemanticsLabel('Common Octopus'), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Common Octopus')),
      isSemantics(label: 'Common Octopus', isButton: true, hasTapAction: true),
    );
    handle.dispose();
  });
}
