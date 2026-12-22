import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_computer/data/services/sidemount_stand_in_sweep.dart';
import 'package:submersion/features/dive_computer/presentation/providers/sidemount_stand_in_providers.dart';
import 'package:submersion/features/dive_computer/presentation/widgets/dive_computer_controls.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_computer_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

const _computerId = 'g2hud';
const _standInKey = ValueKey('dive_computer_stand_in');

class _RecordingNotifier extends StateNotifier<AsyncValue<List<DiveComputer>>>
    implements DiveComputerNotifier {
  _RecordingNotifier() : super(const AsyncValue.data(<DiveComputer>[]));

  final written = <(String, bool, int, int)>[];
  Object? failWith;

  @override
  Future<void> setSidemountStandIn(
    String id, {
    required bool enabled,
    required int realSlot,
    required int leftSlot,
  }) async {
    if (failWith case final error?) throw error;
    written.add((id, enabled, realSlot, leftSlot));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// A sweep with [qualifying] dives to fix.
class _FakeSweep implements SidemountStandInSweep {
  _FakeSweep(this.qualifying);

  final int qualifying;

  @override
  Future<int> countQualifying(
    String computerId,
    ({int realSlot, int leftSlot}) setting,
  ) async => qualifying;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Widget _build(_RecordingNotifier notifier, {int qualifying = 0}) {
  final now = DateTime(2026, 1, 1);
  final computer = DiveComputer(
    id: _computerId,
    name: 'Galileo G2 HUD',
    createdAt: now,
    updatedAt: now,
  );
  final router = GoRouter(
    initialLocation: '/c',
    routes: [
      GoRoute(
        path: '/c',
        builder: (context, state) => const Scaffold(
          body: SingleChildScrollView(
            child: DiveComputerControls(computerId: _computerId),
          ),
        ),
      ),
    ],
  );
  return ProviderScope(
    overrides: [
      settingsProvider.overrideWith((ref) => MockSettingsNotifier()),
      diveComputerNotifierProvider.overrideWith((ref) => notifier),
      sidemountStandInSweepProvider.overrideWithValue(_FakeSweep(qualifying)),
      diveComputerByIdProvider(
        _computerId,
      ).overrideWith((ref) async => computer),
    ],
    child: MaterialApp.router(
      routerConfig: router,
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
    ),
  );
}

/// The sidemount stand-in card (issue #5484) is on every computer's page,
/// and where the page edits nothing in place it writes at once.
void main() {
  testWidgets('the computer page shows the card and turning it on writes '
      'the setting', (tester) async {
    final notifier = _RecordingNotifier();
    await tester.pumpWidget(_build(notifier));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(_standInKey), 200);

    await tester.tap(find.byKey(_standInKey));
    await tester.pumpAndSettle();

    expect(notifier.written, [(_computerId, true, 0, 0)]);
  });

  testWidgets('turning it on there offers to fix past dives', (tester) async {
    final notifier = _RecordingNotifier();
    await tester.pumpWidget(_build(notifier, qualifying: 3));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(_standInKey), 200);

    await tester.tap(find.byKey(_standInKey));
    await tester.pumpAndSettle();

    expect(find.text('Fix 3 past dives from this computer?'), findsOneWidget);
  });

  testWidgets('a write that fails there is logged, not thrown', (tester) async {
    final notifier = _RecordingNotifier()..failWith = StateError('locked');
    await tester.pumpWidget(_build(notifier, qualifying: 3));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(_standInKey), 200);

    await tester.tap(find.byKey(_standInKey));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Fix 3 past dives from this computer?'), findsNothing);
  });
}
