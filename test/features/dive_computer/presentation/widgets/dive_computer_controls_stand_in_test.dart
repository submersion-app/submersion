import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/providers/provider.dart';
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

  @override
  Future<void> setSidemountStandIn(
    String id, {
    required bool enabled,
    required int realSlot,
    required int leftSlot,
  }) async => written.add((id, enabled, realSlot, leftSlot));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Widget _build(_RecordingNotifier notifier) {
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
}
