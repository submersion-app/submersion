import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/units.dart';
import 'package:submersion/features/dive_sites/data/services/download_site_assigner.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/matching/auto_site_assignment.dart';
import 'package:submersion/features/import_wizard/domain/adapters/import_source_adapter.dart';
import 'package:submersion/features/import_wizard/presentation/providers/import_wizard_providers.dart';
import 'package:submersion/features/import_wizard/presentation/widgets/auto_site_assignment_box.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

/// A wizard whose summary state is set up front; Undo is recorded.
class _Wizard extends ImportWizardNotifier {
  _Wizard(ImportWizardState initial, {this.undoFails = false})
    : super(_NoAdapter()) {
    state = initial;
  }

  final bool undoFails;
  int undoCalls = 0;

  /// What an Undo waits for, when set.
  Completer<void>? undoing;

  @override
  Future<void> undoAutoSites() async {
    undoCalls++;
    await undoing?.future;
    if (!mounted) return;
    state = undoFails
        ? state.copyWith(autoSitesUndoFailed: true)
        : state.copyWith(autoSitesUndone: true);
  }
}

class _NoAdapter implements ImportSourceAdapter {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

AutoAssignedDive _linked(String dive, String site, String name, double m) =>
    AutoAssignedDive(
      diveId: dive,
      siteId: site,
      siteName: name,
      distanceMeters: m,
      source: AutoSitePointSource.phone,
      point: const GeoPoint(46.5, 7.5),
    );

void main() {
  Future<_Wizard> pump(
    WidgetTester tester,
    ImportWizardState state, {
    AppSettings settings = const AppSettings(),
    bool undoFails = false,
  }) async {
    final wizard = _Wizard(state, undoFails: undoFails);
    await tester.pumpWidget(
      testApp(
        overrides: [
          ...await getBaseOverrides(
            settingsNotifier: MockSettingsNotifier(settings),
          ),
          importWizardNotifierProvider.overrideWith((ref) => wizard),
        ],
        child: const SingleChildScrollView(child: AutoSiteAssignmentBox()),
      ),
    );
    await tester.pumpAndSettle();
    return wizard;
  }

  testWidgets('shows nothing when no dive was linked', (tester) async {
    await pump(tester, const ImportWizardState());
    expect(find.byType(Card), findsNothing);
  });

  testWidgets('lists each site once, at its nearest distance', (tester) async {
    await pump(
      tester,
      ImportWizardState(
        autoSites: AutoSiteAssignment(
          linked: [
            _linked('d1', 'reef', 'Reef', 62),
            _linked('d2', 'reef', 'Reef', 40),
            _linked('d3', 'jetty', 'Jetty', 85),
          ],
        ),
      ),
    );

    expect(find.text('3 dives linked to sites automatically'), findsOneWidget);
    expect(find.text('Reef (40 m), Jetty (85 m)'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);
  });

  testWidgets('distances follow the diver\'s unit', (tester) async {
    await pump(
      tester,
      ImportWizardState(
        autoSites: AutoSiteAssignment(
          linked: [_linked('d1', 'reef', 'Reef', 40)],
        ),
      ),
      settings: const AppSettings(distanceUnit: DistanceUnit.miles),
    );

    expect(find.text('1 dive linked to a site automatically'), findsOneWidget);
    expect(find.textContaining('ft)'), findsOneWidget);
  });

  testWidgets('Undo unlinks and then says so instead of offering it again', (
    tester,
  ) async {
    final wizard = await pump(
      tester,
      ImportWizardState(
        autoSites: AutoSiteAssignment(
          linked: [_linked('d1', 'reef', 'Reef', 40)],
        ),
      ),
    );

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    expect(wizard.undoCalls, 1);
    expect(find.text('Undo'), findsNothing);
    expect(find.text('Automatic site links undone'), findsOneWidget);
  });

  testWidgets('a failed Undo is reported and can be tried again', (
    tester,
  ) async {
    await pump(
      tester,
      ImportWizardState(
        autoSites: AutoSiteAssignment(
          linked: [_linked('d1', 'reef', 'Reef', 40)],
        ),
      ),
      undoFails: true,
    );

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    expect(find.text('Could not undo the site links'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);
  });

  testWidgets('closing the wizard during an Undo is harmless', (tester) async {
    final wizard = await pump(
      tester,
      ImportWizardState(
        autoSites: AutoSiteAssignment(
          linked: [_linked('d1', 'reef', 'Reef', 40)],
        ),
      ),
    );
    wizard.undoing = Completer<void>();
    await tester.tap(find.text('Undo'));
    await tester.pump();

    await tester.pumpWidget(const SizedBox.shrink());
    wizard.undoing!.complete();
    await tester.pump();

    expect(tester.takeException(), isNull);
  });

  testWidgets('a long site list wraps at phone width', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await pump(
      tester,
      ImportWizardState(
        autoSites: AutoSiteAssignment(
          linked: [
            for (var i = 0; i < 12; i++)
              _linked('d$i', 's$i', 'A rather long dive site name $i', 90),
          ],
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('12 dives linked to sites automatically'), findsOneWidget);
  });
}
