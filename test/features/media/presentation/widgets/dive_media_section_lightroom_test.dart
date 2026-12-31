import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/connected_account.dart'
    as domain;
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/media/presentation/providers/lightroom_providers.dart';
import 'package:submersion/features/media/presentation/widgets/dive_media_section.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_controller.dart';

import '../../../../helpers/test_database.dart';

void main() {
  late SharedPreferences prefs;

  setUp(() async {
    await setUpTestDatabase();
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    // Enabled so the connected-account scan wiring can be verified; the flag
    // defaults to false while Lightroom is pending Adobe review.
    lightroomUiEnabled = true;
  });

  tearDown(() async {
    lightroomUiEnabled = false;
    await tearDownTestDatabase();
  });

  final account = domain.ConnectedAccount(
    id: 'acct1',
    kind: AccountKind.adobeLightroom,
    label: 'Eric',
    accountIdentifier: 'cat1',
    createdAt: DateTime.utc(2026, 7, 1),
    updatedAt: DateTime.utc(2026, 7, 1),
  );

  Future<void> pump(
    WidgetTester tester, {
    domain.ConnectedAccount? withAccount,
    bool open = true,
  }) async {
    // The scan writes into the open card's sitting, so only that card
    // offers it (issue #4673).
    final controller = RecordEditController<Dive>(onSave: (_) async {});
    addTearDown(controller.dispose);
    if (open) {
      controller.unlock(Dive(id: 'd-none', dateTime: DateTime.utc(2026)));
    }
    await tester.runAsync(() async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            lightroomAccountProvider.overrideWith((ref) async => withAccount),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SingleChildScrollView(
                child: DiveMediaSection(
                  diveId: 'd-none',
                  editing: controller.session,
                ),
              ),
            ),
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await tester.pump();
    });
  }

  Future<void> openAddMenu(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.add_photo_alternate));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('shows the Lightroom scan action when connected and taps it '
      'safely for a missing dive', (tester) async {
    await pump(tester, withAccount: account);

    // The scan sits in the add menu.
    await openAddMenu(tester);
    final button = find.text('Scan Lightroom');
    expect(button, findsOneWidget);

    // The dive id does not exist: _scanLightroom loads null and returns
    // without scanning or crashing.
    await tester.runAsync(() async {
      await tester.tap(button);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await tester.pump();
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets('a scan that finishes after the page has closed is quiet', (
    tester,
  ) async {
    await pump(tester, withAccount: account);
    await openAddMenu(tester);
    await tester.runAsync(() async {
      await tester.tap(find.text('Scan Lightroom'));
      // The page goes away while the scan is still running, as when CI is
      // slow or the diver leaves; its snackbar messenger is disposed.
      await tester.pumpWidget(const SizedBox());
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('hides the Lightroom scan action when not connected', (
    tester,
  ) async {
    await pump(tester);
    await openAddMenu(tester);
    expect(find.text('Scan gallery for photos'), findsOneWidget);
    expect(find.text('Scan Lightroom'), findsNothing);
  });

  testWidgets('hides the Lightroom scan action from a card without a '
      'sitting, even when connected', (tester) async {
    await pump(tester, withAccount: account, open: false);
    expect(find.text('Scan Lightroom'), findsNothing);
  });

  testWidgets('hides the Lightroom scan action when lightroomUiEnabled is '
      'false even if connected (pending Adobe review)', (tester) async {
    lightroomUiEnabled = false;
    await pump(tester, withAccount: account);
    await openAddMenu(tester);
    expect(find.text('Scan gallery for photos'), findsOneWidget);
    expect(find.text('Scan Lightroom'), findsNothing);
  });
}
