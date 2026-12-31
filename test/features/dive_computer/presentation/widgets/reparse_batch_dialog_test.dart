import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_batch_service.dart';
import 'package:submersion/features/dive_computer/presentation/providers/reparse_batch_provider.dart';
import 'package:submersion/features/dive_computer/presentation/providers/reparse_providers.dart';
import 'package:submersion/features/dive_computer/presentation/widgets/reparse_batch_dialog.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

/// Runs dive by dive, each dive waiting for its gate, so a test can stop the
/// run at any point.
class _GatedBatch implements ReparseBatchService {
  _GatedBatch(
    int count, {
    this.failing = const {},
    this.errors = const {},
    this.profilesPreserved = 0,
    this.handSetKept = 0,
  }) : gates = [for (var i = 0; i < count; i++) Completer<void>()];

  final int profilesPreserved;
  final int handSetKept;

  final List<Completer<void>> gates;
  final Set<String> failing;
  final Map<String, String> errors;
  String? computerId;

  void release(int index) => gates[index].complete();

  @override
  Future<ReparseBatchResult> run(
    List<String> diveIds, {
    required RawDiveParseFn parseFn,
    String? computerId,
    void Function(int done, int total)? onProgress,
    bool Function()? isCancelled,
  }) async {
    this.computerId = computerId;
    final failures = <ReparseDiveFailure>[];
    var notProcessed = 0;
    for (var i = 0; i < diveIds.length; i++) {
      if (isCancelled?.call() ?? false) {
        notProcessed = diveIds.length - i;
        break;
      }
      await gates[i].future;
      if (failing.contains(diveIds[i])) {
        failures.add(
          ReparseDiveFailure(
            diveId: diveIds[i],
            error: errors[diveIds[i]] ?? 'Exception: bad bytes',
          ),
        );
      }
      onProgress?.call(i + 1, diveIds.length);
    }
    final processed = diveIds.length - notProcessed;
    return ReparseBatchResult(
      total: diveIds.length,
      succeeded: processed - failures.length,
      skipped: 0,
      notProcessed: notProcessed,
      profilesPreserved: profilesPreserved,
      failures: failures,
      handSetKept: handSetKept,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A run that fails as a whole, before reaching any dive.
class _BrokenBatch extends _GatedBatch {
  _BrokenBatch() : super(0);

  @override
  Future<ReparseBatchResult> run(
    List<String> diveIds, {
    required RawDiveParseFn parseFn,
    String? computerId,
    void Function(int done, int total)? onProgress,
    bool Function()? isCancelled,
  }) async => throw StateError('database is closed');
}

void main() {
  late _GatedBatch batch;
  late List<Dive> knownDives;
  var lookupFails = false;

  Future<void> pumpHost(
    WidgetTester tester,
    List<String> diveIds, {
    List<String> otherDiveIds = const [],
  }) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: Consumer(
              builder: (context, ref, _) => Column(
                children: [
                  TextButton(
                    onPressed: () => runReparseBatch(context, ref, diveIds),
                    child: const Text('Start'),
                  ),
                  TextButton(
                    onPressed: () =>
                        runReparseBatch(context, ref, otherDiveIds),
                    child: const Text('Start other'),
                  ),
                ],
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/dives/:id',
          builder: (context, state) =>
              Scaffold(body: Text('Dive page ${state.pathParameters['id']}')),
        ),
      ],
    );
    await tester.pumpWidget(
      testAppRouter(
        router: router,
        locale: const Locale('en'),
        overrides: [
          settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
          reparseBatchServiceProvider.overrideWithValue(batch),
          reparseParseFnProvider.overrideWithValue(
            (vendor, product, model, raw) => throw UnimplementedError(),
          ),
          reparseDiveLookupProvider.overrideWithValue(
            (ids) async => lookupFails
                ? throw StateError('database is closed')
                : [
                    for (final d in knownDives)
                      if (ids.contains(d.id)) d,
                  ],
          ),
        ],
      ),
    );
    await tester.tap(find.text('Start'));
    await tester.pump();
  }

  setUp(() {
    knownDives = const [];
    lookupFails = false;
  });

  testWidgets('shows progress and count while running', (tester) async {
    batch = _GatedBatch(3);
    await pumpHost(tester, ['d1', 'd2', 'd3']);

    expect(find.text('Re-parsing dives'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);

    batch.release(0);
    await tester.pump();
    expect(find.text('Re-parsing 1 of 3 dives'), findsOneWidget);

    batch
      ..release(1)
      ..release(2);
    await tester.pumpAndSettle();
  });

  testWidgets('cancel disables the button and shows Cancelling', (
    tester,
  ) async {
    batch = _GatedBatch(3);
    await pumpHost(tester, ['d1', 'd2', 'd3']);

    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pump();

    final button = tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'Cancelling...'),
    );
    expect(button.onPressed, isNull);

    batch.release(0);
    await tester.pumpAndSettle();
    expect(find.text('Re-parse cancelled'), findsOneWidget);
    expect(find.text('Not processed (cancelled): 2'), findsOneWidget);
  });

  testWidgets('cancel during the last dive still ends in results', (
    tester,
  ) async {
    batch = _GatedBatch(3);
    await pumpHost(tester, ['d1', 'd2', 'd3']);
    batch
      ..release(0)
      ..release(1);
    await tester.pump();

    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pump();
    batch.release(2);
    await tester.pumpAndSettle();

    expect(find.text('Re-parse finished'), findsOneWidget);
    expect(find.text('Re-parsed 3 of 3 dives.'), findsOneWidget);
    expect(find.textContaining('Not processed'), findsNothing);
  });

  testWidgets('results list failed dives and tapping one opens the dive', (
    tester,
  ) async {
    batch = _GatedBatch(2, failing: {'d2'});
    knownDives = [
      Dive(id: 'd2', diveNumber: 12, dateTime: DateTime.utc(2026, 5, 3, 9)),
    ];
    await pumpHost(tester, ['d1', 'd2']);
    batch
      ..release(0)
      ..release(1);
    await tester.pumpAndSettle();

    expect(find.text('Re-parsed 1 of 2 dives.'), findsOneWidget);
    expect(find.text('Failed: 1'), findsOneWidget);
    expect(find.text('Failed dives'), findsOneWidget);
    expect(find.text('Dive #12'), findsOneWidget);
    expect(find.textContaining('bad bytes'), findsOneWidget);

    await tester.tap(find.text('Dive #12'));
    await tester.pumpAndSettle();

    expect(find.text('Dive page d2'), findsOneWidget);
    expect(find.text('Re-parse finished'), findsNothing);
  });

  testWidgets('a failed dive missing from the log renders without details', (
    tester,
  ) async {
    batch = _GatedBatch(1, failing: {'gone'});
    await pumpHost(tester, ['gone']);
    batch.release(0);
    await tester.pumpAndSettle();

    expect(find.text('Unnumbered dive'), findsOneWidget);
    expect(find.textContaining('--'), findsOneWidget);
  });

  testWidgets('missing descriptors show the translated message', (
    tester,
  ) async {
    batch = _GatedBatch(
      1,
      failing: {'d1'},
      errors: {'d1': missingDescriptorsError},
    );
    await pumpHost(tester, ['d1']);
    batch.release(0);
    await tester.pumpAndSettle();

    expect(find.textContaining('Missing dive computer details'), findsOne);
  });

  testWidgets('a request during a run says it was not started (#5530)', (
    tester,
  ) async {
    batch = _GatedBatch(2);
    await pumpHost(tester, ['d1', 'd2'], otherDiveIds: ['d3']);
    expect(find.textContaining('was already running'), findsNothing);

    // The dialog is taken down from outside while the run carries on.
    Navigator.of(tester.element(find.byType(ReparseBatchDialog))).pop();
    await tester.pumpAndSettle();
    expect(find.byType(ReparseBatchDialog), findsNothing);

    await tester.tap(find.text('Start other'));
    await tester.pump();
    expect(find.text('Re-parsing dives'), findsOneWidget);
    expect(find.textContaining('was already running'), findsOneWidget);

    // The results still say so: the diver's own request never ran.
    batch
      ..release(0)
      ..release(1);
    await tester.pumpAndSettle();
    expect(find.text('Re-parse finished'), findsOneWidget);
    expect(find.textContaining('was already running'), findsOneWidget);
  });

  testWidgets('repeating the running request shows it without the note', (
    tester,
  ) async {
    batch = _GatedBatch(2);
    await pumpHost(tester, ['d1', 'd2']);
    Navigator.of(tester.element(find.byType(ReparseBatchDialog))).pop();
    await tester.pumpAndSettle();

    // The same request again: the run going is the diver's own.
    await tester.tap(find.text('Start'));
    await tester.pump();
    expect(find.text('Re-parsing dives'), findsOneWidget);
    expect(find.textContaining('was already running'), findsNothing);

    batch
      ..release(0)
      ..release(1);
    await tester.pumpAndSettle();
    expect(find.text('Re-parse finished'), findsOneWidget);
    expect(find.textContaining('was already running'), findsNothing);
  });

  test('isRunning matches only the same dive IDs and computer', () async {
    batch = _GatedBatch(2);
    final container = ProviderContainer(
      overrides: [
        reparseBatchServiceProvider.overrideWithValue(batch),
        reparseParseFnProvider.overrideWithValue(
          (vendor, product, model, raw) => throw UnimplementedError(),
        ),
        reparseDiveLookupProvider.overrideWithValue((ids) async => const []),
      ],
    );
    addTearDown(container.dispose);
    final notifier = container.read(reparseBatchProvider.notifier);
    expect(notifier.isRunning(['d1', 'd2'], computerId: 'c1'), isFalse);

    final run = notifier.start(['d1', 'd2'], computerId: 'c1');
    expect(notifier.isRunning(['d2', 'd1'], computerId: 'c1'), isTrue);
    expect(notifier.isRunning(['d1', 'd2']), isFalse);
    expect(notifier.isRunning(['d1', 'd2'], computerId: 'c2'), isFalse);
    expect(notifier.isRunning(['d1'], computerId: 'c1'), isFalse);

    batch
      ..release(0)
      ..release(1);
    await run;
    expect(notifier.isRunning(['d1', 'd2'], computerId: 'c1'), isFalse);
  });

  testWidgets('back does not close the dialog while running', (tester) async {
    batch = _GatedBatch(2);
    await pumpHost(tester, ['d1', 'd2']);

    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('Re-parsing dives'), findsOneWidget);

    batch
      ..release(0)
      ..release(1);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Done'));
    await tester.pumpAndSettle();
    expect(find.text('Re-parse finished'), findsNothing);
  });

  testWidgets('a run that fails as a whole still ends in results', (
    tester,
  ) async {
    batch = _BrokenBatch();
    await pumpHost(tester, ['d1', 'd2']);
    await tester.pumpAndSettle();

    // Not a cancellation: the diver never pressed Cancel.
    expect(find.text('Re-parse stopped by an error'), findsOneWidget);
    expect(find.text('Re-parse cancelled'), findsNothing);
    expect(find.textContaining('database is closed'), findsOneWidget);
    expect(find.text('Not processed: 2'), findsOneWidget);
    expect(find.textContaining('(cancelled)'), findsNothing);
    expect(find.textContaining('Re-parsed'), findsNothing);

    await tester.tap(find.widgetWithText(FilledButton, 'Done'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('failed dives still list with their error when they cannot '
      'be read back', (tester) async {
    batch = _GatedBatch(1, failing: {'d1'});
    lookupFails = true;
    await pumpHost(tester, ['d1']);
    batch.release(0);
    await tester.pumpAndSettle();

    expect(find.text('Failed: 1'), findsOneWidget);
    expect(find.text('Unnumbered dive'), findsOneWidget);
    expect(find.textContaining('bad bytes'), findsOneWidget);
  });

  testWidgets('says how many combined dives kept their profile', (
    tester,
  ) async {
    batch = _GatedBatch(2, profilesPreserved: 1);
    await pumpHost(tester, ['d1', 'd2']);
    batch
      ..release(0)
      ..release(1);
    await tester.pumpAndSettle();

    expect(find.text('Re-parsed 2 of 2 dives.'), findsOneWidget);
    expect(
      find.text('Combined dives that kept their profile: 1'),
      findsOneWidget,
    );
  });

  // Values the diver set by hand (issue #4909).
  testWidgets('says how many dives kept values set by hand', (tester) async {
    batch = _GatedBatch(2, handSetKept: 1);
    await pumpHost(tester, ['d1', 'd2']);
    batch
      ..release(0)
      ..release(1);
    await tester.pumpAndSettle();

    expect(
      find.text('Dives that kept values you set by hand: 1'),
      findsOneWidget,
    );
  });

  testWidgets('the confirmation says values set by hand are kept', (
    tester,
  ) async {
    await tester.pumpWidget(
      testApp(
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => confirmBatchReparse(context, count: 3),
            child: const Text('Ask'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Ask'));
    await tester.pumpAndSettle();

    expect(find.text('Values you set by hand are kept.'), findsOneWidget);
    // No snapshot records these, so the confirmation promises nothing for
    // an older edit to them (issue #5528).
    expect(
      find.text(
        'Dive mode, diluent, conservatism, bottom time and cylinder values '
        'you changed in an older version of the app may be replaced.',
      ),
      findsOneWidget,
    );
  });
}
