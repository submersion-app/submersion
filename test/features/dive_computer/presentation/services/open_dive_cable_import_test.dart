import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_computer/domain/entities/dive_computer_connection.dart';
import 'package:submersion/features/dive_computer/domain/services/dive_cable_known_computer.dart';
import 'package:submersion/features/dive_computer/presentation/providers/dive_computer_connection_providers.dart';
import 'package:submersion/features/dive_computer/presentation/providers/download_providers.dart';
import 'package:submersion/features/dive_computer/presentation/services/dive_cable_attach_source.dart';
import 'package:submersion/features/dive_computer/presentation/services/open_dive_cable_import.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_computer_providers.dart';

final _at = DateTime.utc(2026, 12, 1);

const _cable = AttachedDiveCable(vendorId: 0x10C4, productId: 0xEA60);

DiveComputer _computer(String id, {String? item}) => DiveComputer(
  id: id,
  name: id,
  equipmentId: item,
  createdAt: _at,
  updatedAt: _at,
);

List<DiveComputerConnection> _usbHere(String computerId) => [
  DiveComputerConnection(
    id: '$computerId-usb',
    computerId: computerId,
    kind: DiveComputerConnectionKind.usb,
    firstUsedAt: _at,
    lastUsedAt: _at,
    address: 'mares_puck_pro',
  ),
];

Widget _page(String name) => Scaffold(body: Text(name));

GoRouter _router() => GoRouter(
  initialLocation: '/dashboard',
  routes: [
    GoRoute(path: '/dashboard', builder: (_, _) => _page('dashboard')),
    GoRoute(
      path: '/dive-computers',
      builder: (_, _) => _page('computers'),
      routes: [GoRoute(path: 'discover', builder: (_, _) => _page('discover'))],
    ),
    GoRoute(
      path: '/equipment',
      builder: (_, _) => _page('equipment'),
      routes: [
        GoRoute(
          path: ':id',
          builder: (_, state) => _page('item ${state.pathParameters['id']}'),
        ),
      ],
    ),
    GoRoute(
      path: '/transfer',
      builder: (_, _) => _page('transfer'),
      routes: [
        GoRoute(path: 'import-wizard', builder: (_, _) => _page('import')),
      ],
    ),
  ],
);

void main() {
  group('diveCableDestination', () {
    final a = _computer('a', item: 'item-a');
    final b = _computer('b', item: 'item-b');

    String? from(
      String location, {
      List<DiveComputer>? computers,
      DiveComputer? known,
    }) => diveCableDestination(
      current: Uri.parse(location),
      computers: computers ?? [a, b],
      known: known,
    );

    test('the known computer opens from anywhere else', () {
      expect(from('/dashboard', known: a), '/equipment/item-a');
      expect(from('/equipment/item-b', known: a), '/equipment/item-a');
    });

    test('the known computer page, phone or master-detail, stays', () {
      expect(from('/equipment/item-a', known: a), isNull);
      expect(from('/equipment?selected=item-a', known: a), isNull);
      expect(from('/equipment?selected=item-a&mode=edit', known: a), isNull);
      expect(from('/dive-computers/a', known: a), isNull);
    });

    test('with several computers, any computer page stays', () {
      expect(from('/equipment/item-b'), isNull);
      expect(from('/equipment?selected=item-a'), isNull);
    });

    test('an import wizard under Transfer stays', () {
      expect(from('/transfer/import-wizard'), isNull);
      expect(from('/transfer/import-wizard', known: a), isNull);
    });

    test('anywhere else opens the Dive Computers section', () {
      expect(from('/dashboard'), diveCableImportFallbackLocation);
      expect(from('/equipment/other-item'), diveCableImportFallbackLocation);
    });
  });

  group('openDiveCableImport', () {
    Future<(GoRouter, ProviderContainer)> setUpApp(
      WidgetTester tester, {
      required List<DiveComputer> computers,
      Map<String, List<DiveComputerConnection>> connections = const {},
    }) async {
      final container = ProviderContainer(
        overrides: [
          isDownloadingProvider.overrideWithValue(false),
          allDiveComputersProvider.overrideWith((ref) async => computers),
          allDiveComputerConnectionsProvider.overrideWith(
            (ref) async => connections,
          ),
        ],
      );
      addTearDown(container.dispose);
      final router = _router();
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
      return (router, container);
    }

    Future<void> plugIn(
      WidgetTester tester,
      GoRouter router,
      ProviderContainer container,
    ) async {
      await openDiveCableImport(
        container: container,
        router: router,
        cable: _cable,
      );
      await tester.pumpAndSettle();
    }

    testWidgets('a pushed discovery wizard keeps its screen', (tester) async {
      final (router, container) = await setUpApp(tester, computers: []);
      router.go('/dive-computers');
      await tester.pumpAndSettle();
      unawaited(router.push('/dive-computers/discover'));
      await tester.pumpAndSettle();

      await plugIn(tester, router, container);

      expect(router.state.uri.path, '/dive-computers/discover');
      expect(find.text('discover'), findsOneWidget);
    });

    testWidgets('an error page still opens the section', (tester) async {
      final (router, container) = await setUpApp(tester, computers: []);
      router.go('/no-such-page');
      await tester.pumpAndSettle();

      await plugIn(tester, router, container);

      expect(router.state.uri.path, '/transfer');
    });

    testWidgets('a download started during the reads keeps its screen', (
      tester,
    ) async {
      var downloading = false;
      final computers = Completer<List<DiveComputer>>();
      final container = ProviderContainer(
        overrides: [
          isDownloadingProvider.overrideWith((ref) => downloading),
          allDiveComputersProvider.overrideWith((ref) => computers.future),
          allDiveComputerConnectionsProvider.overrideWith(
            (ref) async => const <String, List<DiveComputerConnection>>{},
          ),
        ],
      );
      addTearDown(container.dispose);
      final router = _router();
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      final open = openDiveCableImport(
        container: container,
        router: router,
        cable: _cable,
      );
      downloading = true;
      container.invalidate(isDownloadingProvider);
      computers.complete(const []);
      await open;
      await tester.pumpAndSettle();

      expect(router.state.uri.path, '/dashboard');
    });

    testWidgets('replugging does not stack the computer page', (tester) async {
      final a = _computer('a', item: 'item-a');
      final (router, container) = await setUpApp(
        tester,
        computers: [a],
        connections: {'a': _usbHere('a')},
      );

      await plugIn(tester, router, container);
      await plugIn(tester, router, container);
      expect(router.state.uri.path, '/equipment/item-a');

      router.pop();
      await tester.pumpAndSettle();
      expect(router.state.uri.path, '/dashboard');
    });
  });
}
