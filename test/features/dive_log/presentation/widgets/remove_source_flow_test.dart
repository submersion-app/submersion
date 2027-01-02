import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_log/data/services/dive_source_removal_service.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_providers.dart';
import 'package:submersion/features/dive_log/presentation/widgets/remove_source_flow.dart';
import 'package:submersion/features/weather/presentation/providers/weather_providers.dart';

import '../../../../helpers/fake_moved_weather.dart';
import '../../../../helpers/test_app.dart';

class _FakeRemoval implements DiveSourceRemovalService {
  _FakeRemoval({
    this.shares = false,
    this.sharesThrows = false,
    this.removeThrows = false,
    this.onRemove,
  });

  /// What the removal does to the dive.
  final VoidCallback? onRemove;

  final bool shares;
  final bool sharesThrows;
  final bool removeThrows;
  final removed = <String>[];

  @override
  Future<bool> sharesComputer({
    required String diveId,
    required String sourceId,
  }) async {
    if (sharesThrows) throw StateError('database is locked');
    return shares;
  }

  @override
  Future<SourceRemoval> remove({
    required String diveId,
    required String sourceId,
  }) async {
    if (removeThrows) throw StateError('database is locked');
    removed.add(sourceId);
    onRemove?.call();
    return const SourceRemoval(operationId: 'op-1');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The Remove source flow the dive page and the inbox share (issue #4393).
void main() {
  late _FakeRemoval removal;
  late FakeMovedWeather weather;
  late int changes;
  late List<String> hooks;

  /// What the flow answered: whether a removal was attempted that wrote.
  late List<bool> results;

  Future<void> pump(
    WidgetTester tester, {
    Future<void> Function()? onRemoved,
    Future<void> Function()? onUndone,
    Future<bool> Function(String operationId)? undo,
    bool offerUndo = true,
  }) async {
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          diveSourceRemovalServiceProvider.overrideWithValue(removal),
          bulkConditionsServiceProvider.overrideWithValue(weather),
        ],
        child: Consumer(
          builder: (context, ref, _) => TextButton(
            onPressed: () async => results.add(
              await removeSourceWithUndo(
                context,
                ref,
                diveId: 'd1',
                sourceId: 's2',
                sourceName: 'Perdix 2',
                afterChange: () => changes++,
                onRemoved: onRemoved,
                onUndone: onUndone,
                undo: undo ?? (_) async => true,
                offerUndo: offerUndo,
              ),
            ),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
  }

  setUp(() {
    weather = FakeMovedWeather({'d1'}, entry: DateTime.utc(2026, 7, 1, 10));
    changes = 0;
    hooks = [];
    results = [];
  });

  testWidgets('a shared computer is explained, never confirmed', (
    tester,
  ) async {
    removal = _FakeRemoval(shares: true);
    await pump(tester);

    expect(find.text('Remove this source?'), findsNothing);
    expect(
      find.textContaining('shares its dive computer with another source'),
      findsOneWidget,
    );
    expect(removal.removed, isEmpty);
  });

  testWidgets('a failing preflight says the removal failed', (tester) async {
    removal = _FakeRemoval(sharesThrows: true);
    await pump(tester);

    expect(find.text('Could not remove the source'), findsOneWidget);
    expect(removal.removed, isEmpty);
  });

  testWidgets('a removal that throws says it failed and runs no hook', (
    tester,
  ) async {
    removal = _FakeRemoval(removeThrows: true);
    await pump(tester, onRemoved: () async => hooks.add('removed'));
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();

    expect(find.text('Could not remove the source'), findsOneWidget);
    expect(hooks, isEmpty);
    expect(changes, 0);
    // Nothing was removed: the dive page keeps its sitting (issue #4527).
    expect(results, [false]);
  });

  testWidgets('a confirmed removal runs the hooks and offers Undo', (
    tester,
  ) async {
    removal = _FakeRemoval();
    await pump(
      tester,
      onRemoved: () async => hooks.add('removed'),
      onUndone: () async => hooks.add('undone'),
    );
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();

    expect(removal.removed, ['s2']);
    expect(hooks, ['removed']);
    expect(changes, 1);
    expect(find.text('Source removed'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(hooks, ['removed', 'undone']);
    expect(changes, 2);
  });

  testWidgets('a removal that moves the dive to another hour asks about its '
      'weather before the message (#6272)', (tester) async {
    removal = _FakeRemoval(
      onRemove: () => weather.entry = DateTime.utc(2026, 7, 1, 12),
    );
    await pump(tester);
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();

    expect(find.text('Weather for the new times?'), findsOneWidget);
    expect(find.text('Source removed'), findsNothing);
    expect(results, isEmpty);

    await tester.tap(find.text('Keep'));
    await tester.pumpAndSettle();
    expect(weather.refetched, isEmpty);
    expect(find.text('Source removed'), findsOneWidget);
    expect(results, [true]);
  });

  /// Removes a source, which moves the dive by two hours, and has its weather
  /// replaced.
  Future<void> removeAndReplace(
    WidgetTester tester, {
    Future<bool> Function(String operationId)? undo,
    bool offerUndo = true,
  }) async {
    removal = _FakeRemoval(
      onRemove: () => weather.entry = DateTime.utc(2026, 7, 1, 12),
    );
    await pump(tester, undo: undo, offerUndo: offerUndo);
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Replace'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
  }

  testWidgets('replaced weather is part of the removal, also on a page with '
      'no Undo of its own (#6272)', (tester) async {
    await removeAndReplace(tester, offerUndo: false);
    expect(weather.refetched, [
      {'d1'},
    ]);
    expect(weather.filedUnder, ['op-1']);
    expect(changes, 2);
  });

  testWidgets('Undo leaves the weather to the one revert, so a failed one '
      'puts no old weather back (#6272)', (tester) async {
    await removeAndReplace(tester, undo: (_) async => false);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    expect(weather.restored, isEmpty);
    expect(
      find.textContaining('Undo could not put everything back'),
      findsOneWidget,
    );
  });

  testWidgets('a removal on a page that offers editing has no Undo', (
    tester,
  ) async {
    removal = _FakeRemoval();
    await pump(tester, offerUndo: false);
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();

    expect(removal.removed, ['s2']);
    expect(find.text('Source removed'), findsOneWidget);
    expect(find.text('Undo'), findsNothing);
  });

  testWidgets('a failing hook after the removal still offers Undo', (
    tester,
  ) async {
    removal = _FakeRemoval();
    await pump(
      tester,
      onRemoved: () async => throw StateError('database is locked'),
    );
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();

    expect(removal.removed, ['s2']);
    expect(find.text('Source removed'), findsOneWidget);
    expect(find.text('Could not remove the source'), findsNothing);
    expect(find.text('Undo'), findsOneWidget);
  });

  testWidgets('an Undo that leaves records behind says so', (tester) async {
    removal = _FakeRemoval();
    await pump(
      tester,
      onUndone: () async => throw StateError('database is locked'),
      undo: (_) async => false,
    );
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Undo could not put everything back'),
      findsOneWidget,
    );
  });
}
