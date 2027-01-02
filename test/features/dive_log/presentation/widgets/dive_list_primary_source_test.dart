import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/constants/list_view_mode.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/bulk_primary_source_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_data_source.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_summary.dart';
import 'package:submersion/features/dive_log/domain/services/primary_source_choices.dart';
import 'package:submersion/features/dive_log/presentation/pages/dive_list_page.dart';
import 'package:submersion/features/dive_log/presentation/providers/bulk_primary_source_provider.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_list_content.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/select_items_menu.dart';
import '../../../../helpers/test_database.dart';

class _MockPaginatedNotifier
    extends StateNotifier<AsyncValue<PaginatedDiveListState>>
    implements PaginatedDiveListNotifier {
  _MockPaginatedNotifier(List<DiveSummary> dives)
    : super(
        AsyncValue.data(PaginatedDiveListState(dives: dives, hasMore: false)),
      );

  @override
  Future<void> refresh() async {}

  @override
  Future<void> loadNextPage() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Answers with [offered] and records what is applied and undone.
class _FakeService extends BulkPrimarySourceService {
  _FakeService(this.offered, {this.failed = 0, this.hold})
    : super(DiveRepository());

  final List<PrimarySourceChoice> offered;
  final int failed;

  /// Keeps [apply] running until it completes, when given.
  final Completer<void>? hold;
  final scopes = <Set<String>>[];
  final applied = <List<PrimarySourceSwitch>>[];
  int undone = 0;

  @override
  Future<List<PrimarySourceChoice>> choices(Set<String> diveIds) async {
    scopes.add(diveIds);
    return offered;
  }

  @override
  Future<PrimarySourceSwitchResult> apply(
    List<PrimarySourceSwitch> switches, {
    void Function(int done)? onProgress,
  }) async {
    applied.add(switches);
    onProgress?.call(1);
    await hold?.future;
    final switched = [for (final s in switches.skip(failed)) s.diveId];
    return PrimarySourceSwitchResult(
      operationId: switched.isEmpty ? null : 'op',
      switched: switched,
      failed: failed,
    );
  }

  @override
  Future<bool> undo(PrimarySourceSwitchResult result) async {
    undone++;
    return true;
  }
}

PrimarySourceChoice _choice(
  String computerId, {
  String name = 'Reef Computer',
  String? serial,
  String? sourceFormat,
  List<String> dives = const ['d1'],
  int alreadyPrimary = 0,
  int withoutData = 0,
}) => PrimarySourceChoice(
  computerId: computerId,
  source: DiveDataSource(
    id: 's-$computerId',
    diveId: 'd1',
    computerId: computerId,
    computerModel: name,
    computerSerial: serial,
    sourceFormat: sourceFormat,
    isPrimary: false,
    importedAt: DateTime.utc(2026),
    createdAt: DateTime.utc(2026),
  ),
  switches: [for (final id in dives) (diveId: id, sourceId: '$id-$computerId')],
  alreadyPrimary: alreadyPrimary,
  withoutData: withoutData,
);

/// "Set primary source" in the dive list's selection bar (issue #6318).
void main() {
  setUp(() async {
    await setUpTestDatabase();
  });
  tearDown(tearDownTestDatabase);

  Future<void> pumpList(
    WidgetTester tester,
    BulkPrimarySourceService service,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final summaries = [
      for (final (id, day) in [('d1', 8), ('d2', 9), ('d3', 12)])
        DiveSummary.fromDive(
          Dive(id: id, dateTime: DateTime.utc(2026, 3, day, 9)),
        ),
    ];
    final base = await getBaseOverrides();
    final router = GoRouter(
      initialLocation: '/dives',
      routes: [
        GoRoute(
          path: '/dives',
          builder: (_, _) =>
              const Scaffold(body: DiveListContent(showAppBar: false)),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...base,
          diveListViewModeProvider.overrideWith((ref) => ListViewMode.detailed),
          paginatedDiveListProvider.overrideWith(
            (ref) => _MockPaginatedNotifier(summaries),
          ),
          bulkPrimarySourceServiceProvider.overrideWithValue(service),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();

    Finder tile(String id) =>
        find.byWidgetPredicate((w) => w is DiveListTile && w.diveId == id);
    await enterSelectionViaMenu(tester);
    await tester.tap(tile('d1'));
    await tester.pumpAndSettle();
    await tester.tap(tile('d3'));
    await tester.pumpAndSettle();
  }

  Future<void> invoke(WidgetTester tester) async {
    final inline = find.byKey(
      const ValueKey('selection_action_set_primary_source'),
    );
    if (inline.evaluate().isNotEmpty) {
      await tester.tap(inline);
    } else {
      await tester.tap(find.byKey(const ValueKey('selection_overflow')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Set primary source'));
    }
    await tester.pumpAndSettle();
  }

  testWidgets('says so and keeps the selection when nothing can be switched', (
    tester,
  ) async {
    final service = _FakeService(const []);
    await pumpList(tester, service);

    await invoke(tester);

    expect(service.scopes, [
      {'d1', 'd3'},
    ]);
    expect(
      find.text(
        'None of the selected dives has another computer to switch to.',
      ),
      findsOneWidget,
    );
    expect(find.text('2 selected'), findsOneWidget);
  });

  testWidgets('shows what each computer switches and skips, applies the chosen '
      'one and undoes it', (tester) async {
    final service = _FakeService([
      _choice('dc', serial: '111', alreadyPrimary: 1),
      _choice('file', serial: '222', dives: ['d3'], withoutData: 1),
    ]);
    await pumpList(tester, service);

    await invoke(tester);
    expect(
      find.text('Will be switched: 1\nSkipped, already primary: 1'),
      findsOneWidget,
    );
    expect(
      find.text('Will be switched: 1\nSkipped, no data from it: 1'),
      findsOneWidget,
    );
    // Two computers of one name are told apart by their serial number.
    await tester.tap(find.text('Reef Computer (222)'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Set as primary'));
    await tester.pumpAndSettle();

    expect(service.applied, [
      [(diveId: 'd3', sourceId: 'd3-file')],
    ]);
    expect(find.text('2 selected'), findsNothing);
    expect(find.text('Primary source set. Dives switched: 1'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(service.undone, 1);
    expect(find.text('Primary source put back'), findsOneWidget);
  });

  testWidgets('a file import and a download of one computer are told apart', (
    tester,
  ) async {
    final service = _FakeService([
      _choice('dc', serial: '111', sourceFormat: 'dive_computer'),
      _choice('file', serial: '111', sourceFormat: 'uddf', dives: ['d3']),
    ]);
    await pumpList(tester, service);

    await invoke(tester);

    expect(find.text('Reef Computer (Downloaded)'), findsOneWidget);
    await tester.tap(find.text('Reef Computer (Imported File)'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Set as primary'));
    await tester.pumpAndSettle();
    expect(service.applied, [
      [(diveId: 'd3', sourceId: 'd3-file')],
    ]);
  });

  testWidgets('cancelling changes nothing and keeps the selection', (
    tester,
  ) async {
    final service = _FakeService([_choice('dc')]);
    await pumpList(tester, service);

    await invoke(tester);
    // A name no other choice has stands alone.
    expect(find.text('Reef Computer'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(service.applied, isEmpty);
    expect(find.text('2 selected'), findsOneWidget);
  });

  testWidgets('names the dives that could not be switched', (tester) async {
    final service = _FakeService([
      _choice('dc', dives: ['d1', 'd3']),
    ], failed: 2);
    await pumpList(tester, service);

    await invoke(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Set as primary'));
    await tester.pumpAndSettle();

    expect(find.text('Dives that could not be switched: 2'), findsOneWidget);
    expect(find.text('Undo'), findsNothing);
    expect(find.text('2 selected'), findsOneWidget);
  });

  testWidgets('a page opened from outside during the switch stays, and the '
      'progress dialog under it goes', (tester) async {
    final hold = Completer<void>();
    final service = _FakeService([_choice('dc')], hold: hold);
    await pumpList(tester, service);

    await invoke(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Set as primary'));
    await tester.pumpAndSettle();
    expect(find.text('1 / 1'), findsOneWidget);

    final navigator = Navigator.of(
      tester.element(find.text('1 / 1')),
      rootNavigator: true,
    );
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Buddy card')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    hold.complete();
    await tester.pumpAndSettle();

    expect(find.text('Buddy card'), findsOneWidget);
    expect(find.text('1 / 1', skipOffstage: false), findsNothing);
    navigator.pop();
    await tester.pumpAndSettle();
    expect(find.text('Primary source set. Dives switched: 1'), findsOneWidget);
  });

  testWidgets('the dialog says which values the switch replaces', (
    tester,
  ) async {
    await pumpList(tester, _FakeService([_choice('dc')]));

    await invoke(tester);

    expect(
      find.textContaining('The dive computer shown on each dive becomes'),
      findsOneWidget,
    );
  });
}
