import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/features/safety/domain/entities/incident.dart';
import 'package:submersion/features/safety/presentation/providers/incident_providers.dart';
import 'package:submersion/features/safety/presentation/widgets/dive_incident_card.dart';
import 'package:submersion/features/safety/presentation/widgets/dive_incidents_section.dart';

import '../../../../helpers/test_app.dart';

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

  /// The section on a dive page route, with placeholder pages for the
  /// routes it opens, so its pushes can be followed.
  Future<void> pump(
    WidgetTester tester, {
    List<Incident> incidents = const [],
    Future<List<Incident>> Function(Ref ref)? load,
  }) async {
    final router = GoRouter(
      initialLocation: '/dive',
      routes: [
        GoRoute(
          path: '/dive',
          builder: (context, state) => const Scaffold(
            body: SingleChildScrollView(
              child: DiveIncidentsSection(diveId: 'dive-1'),
            ),
          ),
        ),
        GoRoute(
          path: '/incidents/new',
          builder: (context, state) => Scaffold(
            body: Text('NEW FOR ${state.uri.queryParameters['diveId']}'),
          ),
        ),
        GoRoute(
          path: '/incidents/:id',
          builder: (context, state) =>
              Scaffold(body: Text('OPEN ${state.pathParameters['id']}')),
        ),
      ],
    );
    await tester.pumpWidget(
      testAppRouter(
        locale: const Locale('en'),
        router: router,
        overrides: [
          incidentsForDiveProvider(
            'dive-1',
          ).overrideWith((ref) => load?.call(ref) ?? Future.value(incidents)),
        ],
      ),
    );
    await tester.pumpAndSettle();
  }

  final addButton = find.byKey(const ValueKey('diveIncidents_add'));

  testWidgets('without reports it says so and offers to log one', (
    tester,
  ) async {
    await pump(tester);

    expect(find.text('Near-misses'), findsOneWidget);
    expect(find.text('No near-misses linked to this dive.'), findsOneWidget);
    expect(addButton, findsOneWidget);
  });

  testWidgets('each report is a card showing every written field', (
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
        incident('i2', narrative: 'Lost my buddy at 12 m.'),
      ],
    );

    expect(find.byType(IncidentCard), findsNWidgets(2));
    expect(find.text('Gas supply'), findsNWidgets(2));
    expect(find.text('Free-flow at 18 m.'), findsOneWidget);
    expect(find.text('Lost my buddy at 12 m.'), findsOneWidget);
    expect(find.text('Moderate'), findsNWidgets(2));
    expect(find.text('What contributed'), findsOneWidget);
    expect(find.text('Cold water, old regulator.'), findsOneWidget);
    expect(find.text('What would help next time'), findsOneWidget);
    expect(find.text('Service the first stage.'), findsOneWidget);
  });

  testWidgets('a card leaves out the follow-up fields the diver left empty', (
    tester,
  ) async {
    await pump(tester, incidents: [incident('i1', contributingFactors: '  ')]);

    expect(find.text('What contributed'), findsNothing);
    expect(find.text('What would help next time'), findsNothing);
  });

  testWidgets('a dive with a report still offers to log another, linked to '
      'the dive', (tester) async {
    await pump(tester, incidents: [incident('i1')]);

    expect(addButton, findsOneWidget);
    await tester.tap(addButton);
    await tester.pumpAndSettle();

    expect(find.text('NEW FOR dive-1'), findsOneWidget);
  });

  testWidgets('tapping a card opens its report', (tester) async {
    await pump(tester, incidents: [incident('i1')]);

    await tester.tap(find.byType(IncidentCard));
    await tester.pumpAndSettle();

    expect(find.text('OPEN i1'), findsOneWidget);
  });

  testWidgets('a failed read says so', (tester) async {
    await pump(tester, load: (_) => Future.error(StateError('db closed')));

    expect(find.text('Near-misses'), findsOneWidget);
    expect(
      find.text('Something went wrong. Please try again.'),
      findsOneWidget,
    );
    expect(addButton, findsNothing);
  });

  testWidgets('nothing is drawn, gap included, until the first read lands', (
    tester,
  ) async {
    final pending = Completer<List<Incident>>();
    await pump(tester, load: (_) => pending.future);

    expect(find.text('Near-misses'), findsNothing);
    expect(find.byType(Card), findsNothing);

    pending.complete(const []);
    await tester.pumpAndSettle();
    expect(find.text('Near-misses'), findsOneWidget);
  });

  // Reports are private: on a shared dive, switching profiles must not leave
  // the previous diver's reports up while the new diver's are read.
  testWidgets("a diver switch hides the previous diver's reports until the "
      "new ones land", (tester) async {
    final next = Completer<List<Incident>>();
    await pump(
      tester,
      load: (ref) => ref.watch(_diver) == 'a'
          ? Future.value([incident('i1')])
          : next.future,
    );
    expect(find.byType(IncidentCard), findsOneWidget);

    ProviderScope.containerOf(
      tester.element(find.byType(DiveIncidentsSection)),
    ).read(_diver.notifier).set('b');
    await tester.pump();
    expect(find.byType(IncidentCard), findsNothing);
    expect(find.text('Free-flow at 18 m.'), findsNothing);

    next.complete(const []);
    await tester.pumpAndSettle();
    expect(find.text('No near-misses linked to this dive.'), findsOneWidget);
  });

  // A failed read keeps the value it replaces, and after a switch that is
  // the previous diver's.
  testWidgets("a diver switch whose read fails never shows the previous "
      "diver's reports", (tester) async {
    await pump(
      tester,
      load: (ref) => ref.watch(_diver) == 'a'
          ? Future.value([incident('i1')])
          : Future.error(StateError('db closed')),
    );
    expect(find.byType(IncidentCard), findsOneWidget);

    ProviderScope.containerOf(
      tester.element(find.byType(DiveIncidentsSection)),
    ).read(_diver.notifier).set('b');
    await tester.pumpAndSettle();

    expect(find.byType(IncidentCard), findsNothing);
    expect(find.text('Free-flow at 18 m.'), findsNothing);
    expect(
      find.text('Something went wrong. Please try again.'),
      findsOneWidget,
    );
  });
}

/// Stands in for the active diver the real provider is scoped to.
class _Diver extends Notifier<String> {
  @override
  String build() => 'a';

  void set(String id) => state = id;
}

final _diver = NotifierProvider<_Diver, String>(_Diver.new);
