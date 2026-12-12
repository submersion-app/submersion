import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/safety/domain/entities/incident.dart';
import 'package:submersion/features/safety/presentation/providers/dive_incidents_layout_provider.dart';
import 'package:submersion/features/safety/presentation/providers/incident_providers.dart';
import 'package:submersion/features/safety/presentation/widgets/dive_incident_tiles.dart';
import 'package:submersion/features/safety/presentation/widgets/dive_incidents_section.dart';
import 'package:submersion/features/safety/presentation/widgets/incident_severity_badge.dart';
import 'package:submersion/features/settings/data/repositories/app_settings_repository.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/l10n_test_helpers.dart';

/// Holds raw settings in memory, so the layout choice is read and written
/// without a database.
class _MemorySettings extends AppSettingsRepository {
  _MemorySettings([Map<String, String>? values]) : values = values ?? {};

  final Map<String, String> values;

  /// Writes attempted, failed ones included.
  int writes = 0;

  /// When set, every write fails.
  bool failWrites = false;

  @override
  Future<String?> getRawSetting(String key) async => values[key];

  @override
  Future<void> setRawSetting(String key, String value) async {
    writes++;
    if (failWrites) throw StateError('disk full');
    values[key] = value;
  }
}

void main() {
  final now = DateTime.utc(2026, 7, 16);

  Incident incident(
    String id, {
    IncidentCategory category = IncidentCategory.gasSupply,
    IncidentSeverity severity = IncidentSeverity.moderate,
    String narrative = 'Free-flow at 18 m.',
    String? contributingFactors,
    String? lessonsLearned,
  }) => Incident(
    id: id,
    diveId: 'dive-1',
    occurredAt: now,
    category: category,
    severity: severity,
    narrative: narrative,
    contributingFactors: contributingFactors,
    lessonsLearned: lessonsLearned,
    createdAt: now,
    updatedAt: now,
  );

  Future<_MemorySettings> pump(
    WidgetTester tester, {
    List<Incident> incidents = const [],
    Future<List<Incident>> Function()? load,
    Map<String, String>? stored,
  }) async {
    final settings = _MemorySettings(stored);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appSettingsRepositoryProvider.overrideWithValue(settings),
          incidentsForDiveProvider(
            'dive-1',
          ).overrideWith((ref) => load?.call() ?? Future.value(incidents)),
        ],
        child: localizedMaterialApp(
          home: const Scaffold(
            body: SingleChildScrollView(
              child: DiveIncidentsSection(diveId: 'dive-1'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return settings;
  }

  Future<void> pickLayout(WidgetTester tester, String label) async {
    await tester.tap(find.byKey(const ValueKey('diveIncidents_layoutMenu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  testWidgets('without reports it says so and offers to log one', (
    tester,
  ) async {
    await pump(tester);

    expect(find.text('Near-misses'), findsOneWidget);
    expect(find.text('No near-misses linked to this dive.'), findsOneWidget);
    expect(find.byKey(const ValueKey('diveIncidents_add')), findsOneWidget);
  });

  testWidgets('cards are the default layout and show every written field', (
    tester,
  ) async {
    await pump(
      tester,
      incidents: [
        incident(
          'i1',
          contributingFactors: 'Cold water, old regulator.',
          lessonsLearned: 'Service the first stage.',
        ),
      ],
    );

    expect(find.byType(IncidentCard), findsOneWidget);
    expect(find.byType(IncidentCompactTile), findsNothing);
    expect(find.text('Gas supply'), findsOneWidget);
    expect(find.text('Free-flow at 18 m.'), findsOneWidget);
    expect(find.text('Moderate'), findsOneWidget);
    expect(find.text('What contributed'), findsOneWidget);
    expect(find.text('Cold water, old regulator.'), findsOneWidget);
    expect(find.text('What would help next time'), findsOneWidget);
    expect(find.text('Service the first stage.'), findsOneWidget);
    expect(find.byKey(const ValueKey('diveIncidents_add')), findsNothing);
  });

  testWidgets('a card leaves out the follow-up fields the diver left empty', (
    tester,
  ) async {
    await pump(tester, incidents: [incident('i1', contributingFactors: '  ')]);

    expect(find.text('What contributed'), findsNothing);
    expect(find.text('What would help next time'), findsNothing);
  });

  testWidgets('switching to the compact list shows one line per report and '
      'remembers the choice', (tester) async {
    final settings = await pump(
      tester,
      incidents: [
        incident('i1', contributingFactors: 'Cold water.'),
        incident('i2', severity: IncidentSeverity.serious),
      ],
    );

    await pickLayout(tester, 'Compact list');

    expect(find.byType(IncidentCard), findsNothing);
    expect(find.byType(IncidentCompactTile), findsNWidgets(2));
    expect(find.text('Cold water.'), findsNothing);
    expect(
      settings.values[DiveIncidentsLayoutNotifier.settingKey],
      DiveIncidentsLayout.compact.name,
    );
  });

  testWidgets('the grouped layout puts the most serious reports first', (
    tester,
  ) async {
    await pump(
      tester,
      incidents: [
        incident('i1', severity: IncidentSeverity.minor, narrative: 'Minor'),
        incident(
          'i2',
          severity: IncidentSeverity.serious,
          narrative: 'Serious one',
        ),
        incident(
          'i3',
          severity: IncidentSeverity.serious,
          narrative: 'Serious two',
        ),
      ],
    );

    await pickLayout(tester, 'Grouped by severity');

    // One heading badge per severity present; the tiles under a heading
    // carry none of their own.
    expect(find.byType(IncidentSeverityBadge), findsNWidgets(2));
    expect(find.byType(IncidentCompactTile), findsNWidgets(3));
    expect(find.text('Moderate'), findsNothing);
    final serious = tester.getTopLeft(find.text('Serious')).dy;
    final minorHeading = tester.getTopLeft(find.text('Minor').first).dy;
    expect(serious, lessThan(minorHeading));
    expect(
      tester.getTopLeft(find.text('Serious two')).dy,
      lessThan(minorHeading),
    );
  });

  testWidgets('a stored layout is used on the next visit', (tester) async {
    await pump(
      tester,
      incidents: [incident('i1')],
      stored: {
        DiveIncidentsLayoutNotifier.settingKey:
            DiveIncidentsLayout.compact.name,
      },
    );

    expect(find.byType(IncidentCompactTile), findsOneWidget);
    expect(find.byType(IncidentCard), findsNothing);
  });

  testWidgets('an unknown stored layout falls back to cards', (tester) async {
    await pump(
      tester,
      incidents: [incident('i1')],
      stored: {DiveIncidentsLayoutNotifier.settingKey: 'retired'},
    );

    expect(find.byType(IncidentCard), findsOneWidget);
  });

  testWidgets('a failed read says so', (tester) async {
    await pump(tester, load: () => Future.error(StateError('db closed')));

    expect(find.text('Near-misses'), findsOneWidget);
    expect(
      find.text('Something went wrong. Please try again.'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('diveIncidents_add')), findsNothing);
  });

  testWidgets('nothing is drawn, gap included, until the first read lands', (
    tester,
  ) async {
    final pending = Completer<List<Incident>>();
    await pump(tester, load: () => pending.future);

    expect(find.text('Near-misses'), findsNothing);
    expect(find.byType(Card), findsNothing);

    pending.complete(const []);
    await tester.pumpAndSettle();
    expect(find.text('Near-misses'), findsOneWidget);
  });

  testWidgets('picking the layout already shown writes nothing', (
    tester,
  ) async {
    final settings = await pump(
      tester,
      incidents: [incident('i1')],
      stored: {
        DiveIncidentsLayoutNotifier.settingKey:
            DiveIncidentsLayout.compact.name,
      },
    );

    await pickLayout(tester, 'Compact list');

    expect(settings.writes, 0);
  });

  testWidgets('a failed save says so and puts the stored layout back', (
    tester,
  ) async {
    final settings = await pump(tester, incidents: [incident('i1')]);
    settings.failWrites = true;

    await pickLayout(tester, 'Compact list');

    expect(settings.writes, 1);
    expect(
      find.text('Something went wrong. Please try again.'),
      findsOneWidget,
    );
    expect(find.byType(IncidentCard), findsOneWidget);
    expect(find.byType(IncidentCompactTile), findsNothing);
  });
}
