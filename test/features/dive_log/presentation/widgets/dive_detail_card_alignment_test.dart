import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/deco/entities/deco_status.dart';
import 'package:submersion/core/deco/entities/o2_exposure.dart';
import 'package:submersion/core/deco/entities/tissue_compartment.dart';
import 'package:submersion/core/deco/gas_switch/gas_switch_efficiency.dart';
import 'package:submersion/features/dive_log/presentation/widgets/collapsible_section.dart';
import 'package:submersion/features/dive_log/presentation/widgets/compact_deco_status_card.dart';
import 'package:submersion/features/dive_log/presentation/widgets/compact_tissue_loading_card.dart';
import 'package:submersion/features/dive_log/presentation/widgets/gas_switch_efficiency_card.dart';
import 'package:submersion/features/dive_log/presentation/widgets/o2_toxicity_card.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/info_sheet/info_button.dart';

import '../../../../helpers/mock_providers.dart';

/// The cards on the Dive Details page share one frame (issue #5242): the same
/// margin, so their edges line up down the page; the same 16 px inset, so
/// their content starts on one line; and the info icon in the top end corner
/// of the content, not floating inside it.
const _comp = TissueCompartment(
  compartmentNumber: 1,
  halfTimeN2: 4.0,
  halfTimeHe: 1.51,
  mValueAN2: 1.2599,
  mValueBN2: 0.5050,
  mValueAHe: 1.7424,
  mValueBHe: 0.4245,
);

const _noDeco = DecoStatus(
  compartments: [_comp],
  ndlSeconds: 11022,
  ceilingMeters: 0.0,
  ttsSeconds: 120,
  gfLow: 0.5,
  gfHigh: 0.85,
  decoStops: [],
  currentDepthMeters: 10.0,
  ambientPressureBar: 2.0,
);

const _exposure = O2Exposure(
  cnsStart: 0,
  cnsEnd: 17,
  otu: 49,
  otuStart: 0,
  maxPpO2: 0.96,
  maxPpO2Depth: 20,
);

/// The inset every card's content keeps from the card's edge.
const _inset = 16.0;

/// The margin a plain [Card] takes from the theme.
const _margin = 4.0;

Widget _host(Widget child) {
  return ProviderScope(
    overrides: [settingsProvider.overrideWith((ref) => MockSettingsNotifier())],
    child: MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 600,
            child: SingleChildScrollView(child: child),
          ),
        ),
      ),
    ),
  );
}

/// The visible card: the [Card]'s surface, inside its margin.
Rect _surface(WidgetTester tester) => tester.getRect(
  find.descendant(of: find.byType(Card), matching: find.byType(Material)).first,
);

void _expectFrame(WidgetTester tester, {required String title}) {
  final surface = _surface(tester);
  final card = tester.getRect(find.byType(Card).first);
  final text = tester.getRect(find.text(title));
  final icon = tester.getRect(
    find.descendant(
      of: find.byType(HeaderInfoButton),
      matching: find.byIcon(Icons.info_outline),
    ),
  );

  expect(surface.left - card.left, _margin, reason: 'margin');
  expect(card.right - surface.right, _margin, reason: 'margin');
  expect(icon.right, moreOrLessEquals(surface.right - _inset), reason: 'icon');
  // On the title's line, at the top of the card.
  expect(icon.center.dy, moreOrLessEquals(text.center.dy, epsilon: 1));
  expect(text.left - surface.left, lessThanOrEqualTo(_inset + 30));
}

/// The left edge of the card's first content line: the title, or its leading
/// icon when it has one.
double _contentStart(WidgetTester tester, Finder leading) =>
    tester.getRect(leading).left - _surface(tester).left;

void main() {
  testWidgets('Deco Status keeps the shared frame', (tester) async {
    await tester.pumpWidget(
      _host(const CompactDecoStatusCard(status: _noDeco)),
    );

    _expectFrame(tester, title: 'Deco Status');
    expect(_contentStart(tester, find.byIcon(Icons.check_circle)), _inset);
  });

  testWidgets('Oxygen Toxicity keeps the shared frame', (tester) async {
    await tester.pumpWidget(
      _host(const CompactO2ToxicityPanel(exposure: _exposure)),
    );

    _expectFrame(tester, title: 'Oxygen Toxicity');
    expect(_contentStart(tester, find.byIcon(Icons.air)), _inset);
  });

  testWidgets('Tissue Loading keeps the shared frame', (tester) async {
    await tester.pumpWidget(
      _host(CompactTissueLoadingCard(status: _noDeco, onOpen3dView: () {})),
    );

    _expectFrame(tester, title: 'Tissue Loading');
    expect(_contentStart(tester, find.text('Tissue Loading')), _inset);
  });

  testWidgets('Gas switches keeps the shared frame', (tester) async {
    await tester.pumpWidget(
      _host(
        const GasSwitchEfficiencyCard(
          efficiency: GasSwitchEfficiency(
            evaluated: true,
            windows: [],
            totalExtraDecoSeconds: 0,
          ),
        ),
      ),
    );

    _expectFrame(tester, title: 'Gas switches');
  });

  // Safety Review and Data Sources: their card took no margin, so it ran
  // 4 px past every other card on each side.
  testWidgets('CollapsibleSection takes the cards\' margin', (tester) async {
    await tester.pumpWidget(
      _host(
        CollapsibleSection(
          title: 'Safety Review',
          icon: Icons.shield_outlined,
          isExpanded: true,
          onToggle: (_) {},
          info: (context) => const InfoContent(title: 'Safety Review'),
          child: const Text('Findings'),
        ),
      ),
    );

    final surface = _surface(tester);
    final card = tester.getRect(find.byType(Card));
    expect(surface.left - card.left, _margin);
    expect(card.right - surface.right, _margin);
  });

  // With an expand arrow in the corner, the info icon sits just before it,
  // clear of it rather than touching it.
  for (final variant in ['CollapsibleSection', 'CollapsibleCardSection']) {
    testWidgets('$variant keeps a gap between info icon and arrow', (
      tester,
    ) async {
      InfoContent info(BuildContext context) => const InfoContent(title: 'Gas');
      await tester.pumpWidget(
        _host(
          variant == 'CollapsibleSection'
              ? CollapsibleSection(
                  title: 'Gas',
                  icon: Icons.air,
                  isExpanded: true,
                  onToggle: (_) {},
                  info: info,
                  child: const Text('Body'),
                )
              : CollapsibleCardSection(
                  title: 'Gas',
                  icon: Icons.air,
                  isExpanded: true,
                  onToggle: (_) {},
                  info: info,
                  contentBuilder: (_) => const Text('Body'),
                ),
        ),
      );

      final icon = tester.getRect(find.byIcon(Icons.info_outline));
      final arrow = tester.getRect(find.byIcon(Icons.expand_more));
      expect(arrow.left - icon.right, greaterThanOrEqualTo(8));
      expect(arrow.right, moreOrLessEquals(_surface(tester).right - _inset));
    });
  }
}
