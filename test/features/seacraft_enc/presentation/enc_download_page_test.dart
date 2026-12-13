import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/nav_track/data/services/nav_track_import_service.dart';
import 'package:submersion/features/nav_track/presentation/providers/nav_track_import_flow_providers.dart';
import 'package:submersion/features/seacraft_enc/domain/enc_console_connector.dart';
import 'package:submersion/features/seacraft_enc/presentation/pages/enc_download_page.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../nav_track/data/services/parsers/seacraft_enc_fixtures.dart';
import '../domain/fake_enc_console.dart';

class _Service extends Fake implements NavTrackImportService {
  @override
  Future<Map<String, Set<int>>> storedEncPointCounts() async => const {
    'enc:002': {6},
  };
}

Uint8List _bytes(int length) =>
    Uint8List.fromList(List.generate(length, (i) => i & 0xFF));

const _console = EncConsoleSighting(deviceId: 'dev', name: 'SEACRAFT-TEST');

void main() {
  Map<String, Uint8List> files() => {
    '001.DAT': _bytes(36 * 4),
    '001.LOC': _bytes(16 * 2),
    '002.DAT': _bytes(36 * 6),
    '003.DAT': Uint8List(0),
    '003.LOC': _bytes(16),
  };

  Future<void> pumpPage(WidgetTester tester, FakeConnector connector) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          encConsoleConnectorProvider.overrideWithValue(connector),
          navTrackImportServiceProvider.overrideWithValue(_Service()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => openEncDownloadPage(context),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    // The scan shows an endless progress bar, so the page never settles.
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> connect(WidgetTester tester, FakeConnector connector) async {
    connector.sightings.add(_console);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('enc-console-dev')));
    // The console settles for a moment after its break.
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  /// Removes the page, letting its controller stop the console.
  Future<void> leavePage(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('says when Bluetooth is off', (tester) async {
    await pumpPage(
      tester,
      FakeConnector(FakeConnection({}), state: EncBluetoothState.off),
    );
    expect(find.textContaining('Bluetooth is off'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('offers a new search when the scan fails', (tester) async {
    final connector = FakeConnector(FakeConnection({}));
    await pumpPage(tester, connector);

    connector.sightings.addError(StateError('adapter busy'));
    await tester.pump();

    expect(find.textContaining('Searching for consoles failed'), findsOne);
    await tester.tap(find.text('Search again'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('Searching for consoles...'), findsOneWidget);
    await leavePage(tester);
  });

  testWidgets('lists the routes with the new ones preselected', (tester) async {
    final connector = FakeConnector(FakeConnection(files()));
    await pumpPage(tester, connector);
    expect(find.text('Searching for consoles...'), findsOneWidget);

    await connect(tester, connector);

    expect(find.text('SEACRAFT-TEST'), findsOneWidget);
    expect(find.text('Route 001'), findsOneWidget);
    expect(find.text('Route 002'), findsOneWidget);
    expect(find.textContaining('Already imported'), findsOneWidget);
    expect(find.textContaining('GPS fixes only'), findsOneWidget);
    expect(find.text('Download 1 route'), findsOneWidget);
    final gpsOnly = tester.widget<Checkbox>(
      find.byKey(const ValueKey('enc-route-check-003')),
    );
    expect(gpsOnly.onChanged, isNull);
    await leavePage(tester);
  });

  testWidgets('asks before another console drops unreviewed routes', (
    tester,
  ) async {
    final connection = FakeConnection(files());
    final connector = FakeConnector(connection);
    await pumpPage(tester, connector);
    await connect(tester, connector);

    // 001 downloads and waits for its review.
    await tester.tap(find.byKey(const ValueKey('enc-download-start')));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(find.byKey(const ValueKey('enc-route-review-001')), findsOneWidget);

    // The link drops on the next route.
    connection.dropOnNextRead = true;
    await tester.tap(find.byKey(const ValueKey('enc-route-002')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('enc-download-start')));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('enc-disconnected')),
        matching: find.text('Search again'),
      ),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }

    connector.connection = FakeConnection(files());
    connector.sightings.add(
      const EncConsoleSighting(deviceId: 'other', name: 'SEACRAFT-OTHER'),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('enc-console-other')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Switch console?'), findsOneWidget);
    expect(find.textContaining('SEACRAFT-TEST'), findsOneWidget);

    // Staying keeps the search, and the route it would have dropped.
    await tester.tap(find.byKey(const ValueKey('enc-switch-stay')));
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('Switch console?'), findsNothing);
    expect(find.byKey(const ValueKey('enc-console-other')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('enc-console-other')));
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    await tester.tap(find.byKey(const ValueKey('enc-switch-confirm')));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('SEACRAFT-OTHER'), findsOneWidget);
    expect(find.byKey(const ValueKey('enc-route-review-001')), findsNothing);
    await leavePage(tester);
  });

  testWidgets('downloads, offers the review and asks before leaving', (
    tester,
  ) async {
    final connector = FakeConnector(FakeConnection(files()));
    await pumpPage(tester, connector);
    await connect(tester, connector);

    await tester.tap(find.byKey(const ValueKey('enc-download-start')));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }

    expect(find.byKey(const ValueKey('enc-route-review-001')), findsOneWidget);

    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.maybePop();
    await tester.pumpAndSettle();
    expect(find.text('Leave the download?'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('enc-leave-confirm')));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(find.text('open'), findsOneWidget);
    expect(connector.connection.closed, isTrue);
    expect(connector.connection.commands.last, '@BRK#');
  });

  testWidgets('says when Bluetooth may not be used or is missing', (
    tester,
  ) async {
    await pumpPage(
      tester,
      FakeConnector(FakeConnection({}), state: EncBluetoothState.unauthorized),
    );
    expect(find.textContaining('may not use Bluetooth'), findsOneWidget);
    await leavePage(tester);

    await pumpPage(
      tester,
      FakeConnector(FakeConnection({}), state: EncBluetoothState.unsupported),
    );
    expect(find.textContaining('Bluetooth is not available'), findsOneWidget);
    await leavePage(tester);
  });

  testWidgets('offers a new search when the console cannot be read', (
    tester,
  ) async {
    final connector = FakeConnector(FakeConnection(files()))
      ..failConnect = true;
    await pumpPage(tester, connector);
    await connect(tester, connector);

    expect(find.textContaining('Could not read the console'), findsOneWidget);
    await tester.tap(find.text('Search again'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('Searching for consoles...'), findsOneWidget);
    await leavePage(tester);
  });

  testWidgets('says when the console holds no routes', (tester) async {
    final connector = FakeConnector(FakeConnection({}));
    await pumpPage(tester, connector);
    await connect(tester, connector);

    expect(find.text('The console holds no routes.'), findsOneWidget);
    await leavePage(tester);
  });

  testWidgets('tapping a route selects it, and a long one estimates hours', (
    tester,
  ) async {
    final connector = FakeConnector(
      FakeConnection(files(), listedSizes: const {'001.DAT': 72 * 15000}),
    );
    await pumpPage(tester, connector);
    await connect(tester, connector);
    expect(find.textContaining('1h 3min'), findsOneWidget);
    expect(find.text('Download 1 route'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('enc-route-002')));
    await tester.pump();

    expect(find.text('Download 2 routes'), findsOneWidget);
    await leavePage(tester);
  });

  testWidgets('a dropped link marks the route failed and offers a new '
      'search', (tester) async {
    final connection = FakeConnection(files())..dropOnNextRead = true;
    final connector = FakeConnector(connection);
    await pumpPage(tester, connector);
    await connect(tester, connector);

    await tester.tap(find.byKey(const ValueKey('enc-download-start')));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }

    expect(find.byKey(const ValueKey('enc-disconnected')), findsOneWidget);
    expect(find.text('Failed'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('enc-disconnected')),
        matching: find.text('Search again'),
      ),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('Searching for consoles...'), findsOneWidget);
    await leavePage(tester);
  });

  testWidgets('selects all routes and none with one tap', (tester) async {
    final connector = FakeConnector(FakeConnection(files()));
    await pumpPage(tester, connector);
    await connect(tester, connector);
    expect(find.text('Download 1 route'), findsOneWidget);

    await tester.tap(find.text('Select all'));
    await tester.pump();
    expect(find.text('Download 2 routes'), findsOneWidget);

    await tester.tap(find.text('Select none'));
    await tester.pump();
    expect(find.text('Download'), findsOneWidget);
    expect(find.text('Select all'), findsOneWidget);
    await leavePage(tester);
  });

  testWidgets('Stop ends the download and keeps the console', (tester) async {
    final connector = FakeConnector(FakeConnection(files()));
    await pumpPage(tester, connector);
    await connect(tester, connector);
    await tester.tap(find.text('Select all'));
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('enc-download-start')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('enc-download-start')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('enc-download-stop')));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }

    expect(find.byKey(const ValueKey('enc-download-stop')), findsNothing);
    expect(find.text('Download 2 routes'), findsOneWidget);
    expect(find.byKey(const ValueKey('enc-disconnected')), findsNothing);
    expect(connector.connection.closed, isFalse);
    await leavePage(tester);
  });

  testWidgets('a failed route says why', (tester) async {
    final connector = FakeConnector(FakeConnection(files(), corruptBlock: 1));
    await pumpPage(tester, connector);
    await connect(tester, connector);

    await tester.tap(find.byKey(const ValueKey('enc-download-start')));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }

    expect(find.text('Failed'), findsOneWidget);
    expect(find.text('Damaged data. Try again.'), findsOneWidget);
    await leavePage(tester);
  });

  testWidgets('a downloaded route shows when it was recorded', (tester) async {
    final dat = encDat([
      for (var i = 0; i < 4; i++) EncRecordSpec(utcSeconds: 1700000000 + i),
    ]);
    final connector = FakeConnector(FakeConnection({'001.DAT': dat}));
    await pumpPage(tester, connector);
    await connect(tester, connector);
    expect(find.textContaining('Recorded'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('enc-download-start')));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }

    expect(find.textContaining('Recorded'), findsOneWidget);
    await leavePage(tester);
  });
}
