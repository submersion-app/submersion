import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/features/trips/presentation/widgets/trip_photo_section.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/test_database.dart';

void main() {
  setUp(() async {
    await setUpTestDatabase();
    // Enabled so the scan-button wiring can be verified; the flag defaults to
    // false while Lightroom is pending Adobe review.
    lightroomUiEnabled = true;
  });
  tearDown(() async {
    lightroomUiEnabled = false;
    await tearDownTestDatabase();
  });

  Future<void> pump(
    WidgetTester tester, {
    VoidCallback? onLightroomScanPressed,
  }) async {
    await tester.runAsync(() async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: TripPhotoSection(
                tripId: 't1',
                onScanPressed: () {},
                onLightroomScanPressed: onLightroomScanPressed,
              ),
            ),
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await tester.pump();
    });
  }

  testWidgets('shows the Lightroom scan button only when a handler is '
      'provided, and taps reach it', (tester) async {
    var taps = 0;
    await pump(tester, onLightroomScanPressed: () => taps++);

    // The scans sit in one menu; with nothing to add it is named for them.
    await tester.tap(find.byTooltip('Scan for photos'));
    await tester.pumpAndSettle();
    final item = find.text('Scan Lightroom');
    expect(item, findsOneWidget);
    await tester.tap(item);
    await tester.pumpAndSettle();
    expect(taps, 1);
  });

  testWidgets('hides the Lightroom scan button without a handler', (
    tester,
  ) async {
    await pump(tester);
    // The device scan alone: a plain button, with no menu to hold Lightroom.
    expect(find.byTooltip('Scan device gallery'), findsOneWidget);
    expect(find.byTooltip('Scan for photos'), findsNothing);
    expect(find.text('Scan Lightroom'), findsNothing);
  });

  testWidgets('hides the Lightroom scan button when lightroomUiEnabled is '
      'false even with a handler (pending Adobe review)', (tester) async {
    lightroomUiEnabled = false;
    await pump(tester, onLightroomScanPressed: () {});
    expect(find.byTooltip('Scan for photos'), findsNothing);
    expect(find.text('Scan Lightroom'), findsNothing);
  });
}
