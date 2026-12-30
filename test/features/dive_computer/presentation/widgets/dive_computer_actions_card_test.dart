import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/features/dive_computer/domain/entities/dive_computer_connection.dart';
import 'package:submersion/features/dive_computer/presentation/providers/dive_computer_connection_providers.dart';
import 'package:submersion/features/dive_computer/presentation/providers/reparse_providers.dart';
import 'package:submersion/features/dive_computer/presentation/widgets/dive_computer_actions_card.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';

import '../../../../helpers/test_app.dart';

void main() {
  final computer = DiveComputer(
    id: 'dc-1',
    name: 'Perdix',
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );

  testWidgets('the re-parse all confirmation says what an older edit may '
      'lose (issue #5528)', (tester) async {
    await tester.pumpWidget(
      testApp(
        overrides: [
          rawDataCountProvider(
            computer.id,
          ).overrideWith((ref) async => (withRawData: 3, withoutRawData: 0)),
        ],
        child: SingleChildScrollView(
          child: DiveComputerActionsCard(computer: computer),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('dive_computer_reparse_all')));
    await tester.pumpAndSettle();

    expect(find.text('Values you set by hand are kept.'), findsOneWidget);
    expect(
      find.text(
        'Dive mode, diluent, conservatism, bottom time and cylinder values '
        'you changed in an older version of the app may be replaced.',
      ),
      findsOneWidget,
    );

    // Cancel: nothing is re-parsed.
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });

  group('a computer with no direct connection (issue #6331)', () {
    DiveComputerConnection connection(DiveComputerConnectionKind kind) =>
        DiveComputerConnection(
          id: kind.name,
          computerId: 'dc-1',
          kind: kind,
          firstUsedAt: DateTime.utc(2026),
          lastUsedAt: DateTime.utc(2026),
        );

    Future<void> pump(
      WidgetTester tester,
      List<DiveComputerConnectionKind> kinds, {
      DiveComputer? saved,
    }) async {
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => Scaffold(
              body: SingleChildScrollView(
                child: DiveComputerActionsCard(computer: saved ?? computer),
              ),
            ),
          ),
          for (final path in [
            '/dive-computers/discover',
            '/dive-computers/dc-1/download',
            '/transfer/import-wizard',
          ])
            GoRoute(
              path: path,
              builder: (_, state) => Scaffold(body: Text('${state.uri}')),
            ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        testAppRouter(
          router: router,
          locale: const Locale('en'),
          overrides: [
            rawDataCountProvider(
              computer.id,
            ).overrideWith((ref) async => (withRawData: 0, withoutRawData: 0)),
            diveComputerConnectionsProvider(computer.id).overrideWith(
              (ref) async => [for (final kind in kinds) connection(kind)],
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('offers to connect it, and the file import second', (
      tester,
    ) async {
      await pump(tester, [DiveComputerConnectionKind.file]);
      expect(find.text('Download Dives'), findsNothing);
      expect(find.widgetWithText(OutlinedButton, 'Import from File'), findsOne);

      await tester.tap(find.widgetWithText(FilledButton, 'Connect computer'));
      await tester.pumpAndSettle();
      expect(
        find.text('/dive-computers/discover?computer=dc-1'),
        findsOneWidget,
      );
    });

    testWidgets('a connected computer downloads as before', (tester) async {
      await pump(tester, [
        DiveComputerConnectionKind.file,
        DiveComputerConnectionKind.ble,
      ]);
      expect(find.text('Connect computer'), findsNothing);
      await tester.tap(find.widgetWithText(FilledButton, 'Download Dives'));
      await tester.pumpAndSettle();
      expect(find.text('/dive-computers/dc-1/download'), findsOneWidget);
    });

    for (final watch in [
      computer.copyWith(model: 'Garmin Descent G2'),
      computer.copyWith(manufacturer: 'Apple', model: 'Apple Watch'),
    ]) {
      testWidgets('a watch that cannot be connected keeps its download page: '
          '${watch.model}', (tester) async {
        await pump(tester, [DiveComputerConnectionKind.file], saved: watch);
        expect(find.text('Connect computer'), findsNothing);
        expect(find.text('Download Dives'), findsOneWidget);
      });
    }
  });
}
