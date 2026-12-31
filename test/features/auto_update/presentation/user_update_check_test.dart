import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/auto_update/data/services/update_service.dart';
import 'package:submersion/features/auto_update/domain/entities/update_status.dart';
import 'package:submersion/features/auto_update/presentation/providers/update_providers.dart';
import 'package:submersion/features/auto_update/presentation/user_update_check.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// An updater like Sparkle mid-download: it holds a user check or starts it.
class _Updater extends UpdateService {
  _Updater({required this.holds});

  final bool holds;
  int userChecks = 0;

  @override
  Future<UpdateStatus> checkForUpdate() async => const UpToDate();

  @override
  Future<UserUpdateCheck> checkForUpdateInteractively() async {
    userChecks++;
    return UserUpdateCheck(const UpToDate(), heldForBackgroundSession: holds);
  }
}

const _notice =
    "The update is still downloading. Its window opens when it's ready.";

void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({'auto_update_enabled': false});
    prefs = await SharedPreferences.getInstance();
  });

  Future<WidgetRef> pumpApp(
    WidgetTester tester,
    _Updater updater,
    GlobalKey<ScaffoldMessengerState> messenger,
  ) async {
    late WidgetRef captured;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          updateServiceProvider.overrideWith((ref) async => updater),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          // Below the localizations, as the app places its messenger.
          builder: (context, child) =>
              ScaffoldMessenger(key: messenger, child: child!),
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) {
                captured = ref;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      ),
    );
    return captured;
  }

  /// Runs a click in fake time, so the notice's clock moves with pump.
  Future<void> click(
    WidgetTester tester,
    WidgetRef ref,
    ScaffoldMessengerState? Function() messenger,
  ) async {
    final done = runUserUpdateCheck(
      ref.read(updateStatusProvider.notifier),
      messenger: messenger,
    );
    await tester.pump();
    await done;
    await tester.pump();
  }

  /// A snack bar's display timer starts only once its entrance animation
  /// ends, so one long pump would leave it on screen.
  Future<void> outlastNotice(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  }

  /// Sparkle shows nothing while its silent download runs, so a held click
  /// would look ignored without the notice (#5472).
  testWidgets('says the update is still downloading when the check is held', (
    tester,
  ) async {
    final updater = _Updater(holds: true);
    final messenger = GlobalKey<ScaffoldMessengerState>();
    final ref = await pumpApp(tester, updater, messenger);

    await click(tester, ref, () => messenger.currentState);

    expect(updater.userChecks, 1);
    expect(find.text(_notice), findsOneWidget);
    await outlastNotice(tester);
  });

  testWidgets('repeated held clicks show the notice once', (tester) async {
    final updater = _Updater(holds: true);
    final messenger = GlobalKey<ScaffoldMessengerState>();
    final ref = await pumpApp(tester, updater, messenger);
    ScaffoldMessengerState? target() => messenger.currentState;

    await click(tester, ref, target);
    await click(tester, ref, target);
    expect(updater.userChecks, 2);
    expect(find.text(_notice), findsOneWidget);

    // Past the first notice: no queued copy follows it.
    await outlastNotice(tester);
    expect(find.text(_notice), findsNothing);

    // Once it has gone, a later held click shows it again.
    await click(tester, ref, target);
    expect(find.text(_notice), findsOneWidget);
    await outlastNotice(tester);
  });

  /// clearSnackBars drops a queued snack bar without closing it, so the
  /// notice cannot count as showing for good once queued behind another.
  testWidgets('a notice dropped from the queue does not block later ones', (
    tester,
  ) async {
    final updater = _Updater(holds: true);
    final messenger = GlobalKey<ScaffoldMessengerState>();
    final ref = await pumpApp(tester, updater, messenger);
    ScaffoldMessengerState? target() => messenger.currentState;

    messenger.currentState!.showSnackBar(
      const SnackBar(content: Text('Synced')),
    );
    await click(tester, ref, target);
    messenger.currentState!.clearSnackBars();
    await outlastNotice(tester);
    expect(find.text(_notice), findsNothing);

    await tester.pump(const Duration(seconds: 30));
    await click(tester, ref, target);
    expect(find.text(_notice), findsOneWidget);
    await outlastNotice(tester);
  });

  testWidgets('says nothing when the updater opens its window at once', (
    tester,
  ) async {
    final updater = _Updater(holds: false);
    final messenger = GlobalKey<ScaffoldMessengerState>();
    final ref = await pumpApp(tester, updater, messenger);

    await click(tester, ref, () => messenger.currentState);

    expect(updater.userChecks, 1);
    expect(find.text(_notice), findsNothing);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('a held check with no messenger left shows nothing', (
    tester,
  ) async {
    final updater = _Updater(holds: true);
    final messenger = GlobalKey<ScaffoldMessengerState>();
    final ref = await pumpApp(tester, updater, messenger);

    await click(tester, ref, () => null);

    expect(updater.userChecks, 1);
    expect(find.text(_notice), findsNothing);
    await tester.pump(const Duration(seconds: 6));
  });
}
