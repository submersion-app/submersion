import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/router/nav_shortcut_pages.dart';
import 'package:submersion/features/connections/presentation/pages/connections_page.dart';
import 'package:submersion/features/gas_calculators/presentation/pages/gas_blender_detail_page.dart';
import 'package:submersion/features/gas_calculators/presentation/pages/gas_calculator_detail_page.dart';
import 'package:submersion/features/import_wizard/presentation/pages/universal_import_wizard_route.dart';
import 'package:submersion/features/insights/presentation/pages/insights_gas_page.dart';
import 'package:submersion/features/planner/presentation/pages/plan_canvas_page.dart';
import 'package:submersion/features/transfer/presentation/pages/transfer_computers_page.dart';
import 'package:submersion/shared/widgets/nav/nav_shortcuts.dart';

void main() {
  test('every catalog shortcut has a page and nothing else does', () {
    expect(
      kNavShortcutPages.keys.toSet(),
      kNavShortcuts.map((s) => s.id).toSet(),
    );
  });

  test('no two shortcuts open the same page', () {
    // The calculators of each gas hub share a page type and differ by toolId;
    // every other shortcut opens a page type of its own, so a copy-pasted entry that
    // builds a neighbour's page shows up as a repeated type.
    final types = <Type, String>{};
    for (final entry in kNavShortcutPages.entries) {
      final page = entry.value(const {});
      if (page is GasCalculatorDetailPage) {
        expect(entry.key, 'gas-${page.toolId}');
        continue;
      }
      if (page is GasBlenderDetailPage) {
        // The trimix blender keeps the id it was stored under before the hub.
        expect(
          entry.key,
          page.toolId == 'trimix'
              ? 'gas-blender'
              : 'gas-blender-${page.toolId}',
        );
        continue;
      }
      final other = types[page.runtimeType];
      expect(other, isNull, reason: '${entry.key} builds the page of $other');
      types[page.runtimeType] = entry.key;
    }
  });

  test('builders build the canonical page', () {
    final blender = kNavShortcutPages['gas-blender']!(const {});
    expect(blender, isA<GasBlenderDetailPage>());
    expect((blender as GasBlenderDetailPage).toolId, 'trimix');
    expect(
      kNavShortcutPages['insights-gas']!(const {}),
      isA<InsightsGasPage>(),
    );
    expect(
      kNavShortcutPages['import-wizard']!(const {}),
      isA<UniversalImportWizardRoute>(),
    );
    expect(
      kNavShortcutPages['transfer-computers']!(const {}),
      isA<TransferComputersPage>(),
    );
  });

  test('the dive planner shortcut starts a new plan (#5872)', () {
    final planner = kNavShortcutPages['dive-planner']!(const {});
    expect(planner, isA<PlanCanvasPage>());
    expect((planner as PlanCanvasPage).startFresh, isTrue);
    expect(planner.planId, isNull);
  });

  test('a page that reads its URL gets the alias query', () {
    final page =
        kNavShortcutPages['connections']!(const {'mode': 'graph'})
            as ConnectionsPage;
    expect(page.args.mode, 'graph');
  });
}
