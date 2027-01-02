import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_computer/data/services/backup_cylinder_sweep.dart';
import 'package:submersion/features/dive_computer/presentation/providers/backup_cylinder_providers.dart';
import 'package:submersion/features/dive_computer/presentation/widgets/backup_cylinder_removal.dart';
import 'package:submersion/features/dive_computer/presentation/widgets/dive_computer_controls.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_computer_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

const _computerId = 'c1';
const _switchKey = ValueKey('dive_computer_backup');
const _removePast = ValueKey('backup_remove_past');
const _readings = ValueKey('backup_include_readings');
const _confirm = ValueKey('backup_remove_confirm');

class _RecordingNotifier extends StateNotifier<AsyncValue<List<DiveComputer>>>
    implements DiveComputerNotifier {
  _RecordingNotifier() : super(const AsyncValue.data(<DiveComputer>[]));

  final written = <(String, bool)>[];

  @override
  Future<void> setBackup(String id, bool isBackup) async =>
      written.add((id, isBackup));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// Removes whatever it is given, or fails.
class _FakeSweep implements BackupCylinderSweep {
  _FakeSweep(this.found, {this.failWith, this.failedDives = 0});

  final BackupCylinderPlan found;
  final int failedDives;
  final Object? failWith;
  final removed = <Map<String, List<String>>>[];
  final announced = <List<String>>[];

  @override
  Future<BackupCylinderPlan> plan(String computerId, {String? diveId}) async =>
      found;

  @override
  Future<BackupCylinderResult> remove(
    BackupCylinderPlan plan, {
    required bool includeReadings,
    void Function(int done, int total)? onProgress,
  }) async {
    if (failWith case final error?) throw error;
    final tanksByDive = plan.selected(includeReadings: includeReadings);
    removed.add(tanksByDive);
    onProgress?.call(1, 1);
    return (
      cylinders: countCylinders(tanksByDive).cylinders,
      diveIds: [...tanksByDive.keys],
      failedDives: failedDives,
      operationId: 'op',
    );
  }

  @override
  void announce(List<String> diveIds) => announced.add(diveIds);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _both = BackupCylinderPlan(
  computerId: _computerId,
  unused: {
    'a': ['a1', 'a2'],
    'b': ['b1'],
  },
  withReadings: {
    'b': ['b2'],
  },
);

MaterialApp _app(Widget child) => MaterialApp(
  locale: const Locale('en'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: child),
);

Widget _page(_RecordingNotifier notifier, {required bool isBackup}) {
  final now = DateTime(2026, 1, 1);
  return ProviderScope(
    overrides: [
      settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
      diveComputerNotifierProvider.overrideWith((ref) => notifier),
      backupCylinderSweepProvider.overrideWithValue(
        _FakeSweep(const BackupCylinderPlan(computerId: _computerId)),
      ),
      diveComputerByIdProvider(_computerId).overrideWith(
        (ref) async => DiveComputer(
          id: _computerId,
          name: 'Petrel',
          isBackup: isBackup,
          createdAt: now,
          updatedAt: now,
        ),
      ),
    ],
    child: _app(
      const SingleChildScrollView(
        child: DiveComputerControls(computerId: _computerId),
      ),
    ),
  );
}

/// Issue #6410: the computer page's backup card, and the removal it offers.
void main() {
  testWidgets('turning it on writes the mark', (tester) async {
    final notifier = _RecordingNotifier();
    await tester.pumpWidget(_page(notifier, isBackup: false));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(_switchKey));
    expect(find.byKey(_removePast), findsNothing);

    await tester.tap(find.byKey(_switchKey));
    await tester.pumpAndSettle();

    expect(notifier.written, [(_computerId, true)]);
  });

  testWidgets('a backup computer offers to clean up past dives, and says '
      'when there is nothing to remove', (tester) async {
    await tester.pumpWidget(_page(_RecordingNotifier(), isBackup: true));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(_removePast));

    await tester.tap(find.byKey(_removePast));
    await tester.pumpAndSettle();

    expect(find.text('No extra cylinders found'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
  });

  group('removal', () {
    late List<String?> undone;
    bool? answered;

    setUp(() {
      undone = [];
      answered = null;
    });

    Future<void> open(
      WidgetTester tester,
      _FakeSweep sweep, {
      bool undoWhole = true,
    }) async {
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) => TextButton(
              onPressed: () async => answered = await removeBackupCylinders(
                context,
                sweep: sweep,
                computerId: _computerId,
                undo: (id) async {
                  undone.add(id);
                  return undoWhole;
                },
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('removes the unused cylinders only, with one Undo', (
      tester,
    ) async {
      final sweep = _FakeSweep(_both);
      await open(tester, sweep);
      expect(find.text('3 cylinders on 2 dives'), findsOneWidget);

      await tester.tap(find.byKey(_confirm));
      await tester.pumpAndSettle();
      expect(sweep.removed, [_both.unused]);
      expect(answered, isTrue);
      expect(find.text('Removed 3 cylinders on 2 dives'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(undone, ['op']);
      expect(sweep.announced, [
        ['a', 'b'],
      ]);
    });

    testWidgets('ticking the option takes the ones with readings too', (
      tester,
    ) async {
      final sweep = _FakeSweep(_both);
      await open(tester, sweep);

      await tester.tap(find.byKey(_readings));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(_confirm));
      await tester.pumpAndSettle();

      expect(countCylinders(sweep.removed.single), (cylinders: 4, dives: 2));
    });

    testWidgets('with nothing but readings, Remove waits for the tick', (
      tester,
    ) async {
      await open(
        tester,
        _FakeSweep(
          BackupCylinderPlan(
            computerId: _computerId,
            withReadings: _both.withReadings,
          ),
        ),
      );
      FilledButton button() =>
          tester.widget<FilledButton>(find.byKey(_confirm));
      expect(button().onPressed, isNull);

      await tester.tap(find.byKey(_readings));
      await tester.pumpAndSettle();
      expect(button().onPressed, isNotNull);
    });

    testWidgets('Cancel removes nothing', (tester) async {
      final sweep = _FakeSweep(_both);
      await open(tester, sweep);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(sweep.removed, isEmpty);
      expect(answered, isFalse);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('a run that throws closes the dialog and offers no Undo', (
      tester,
    ) async {
      await open(tester, _FakeSweep(_both, failWith: StateError('locked')));
      await tester.tap(find.byKey(_confirm));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.text('Undo'), findsNothing);
      expect(answered, isFalse);
    });

    testWidgets('dives that failed are named beside what was removed', (
      tester,
    ) async {
      await open(tester, _FakeSweep(_both, failedDives: 2));
      await tester.tap(find.byKey(_confirm));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Removed 3 cylinders on 2 dives. '),
        findsOneWidget,
      );
      expect(find.textContaining('2 failed'), findsOneWidget);
    });

    testWidgets('an Undo that misses something says so', (tester) async {
      await open(tester, _FakeSweep(_both), undoWhole: false);
      await tester.tap(find.byKey(_confirm));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(find.text('Not everything could be restored'), findsOneWidget);
    });

    testWidgets('fits a phone with large text and a large logbook', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final many = {
        for (var i = 0; i < 15000; i++) 'd$i': ['t$i'],
      };
      await open(
        tester,
        _FakeSweep(
          BackupCylinderPlan(
            computerId: _computerId,
            unused: many,
            withReadings: many,
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.textContaining('15000'), findsWidgets);
    });
  });
}
