import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/features/media/presentation/widgets/immich_scan_icon.dart';
import 'package:submersion/features/media/presentation/widgets/media_add_menu.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

void main() {
  final taps = <String>[];
  setUp(taps.clear);

  MediaAddEntry entry(String label) => MediaAddEntry(
    label: label,
    icon: const Icon(Icons.add),
    onSelected: () => taps.add(label),
  );

  Future<void> pump(
    WidgetTester tester,
    Widget Function(BuildContext context, WidgetRef ref) build, {
    Set<String> immichSignedIn = const {},
  }) async {
    await tester.pumpWidget(
      // Keyed: each pump gets a fresh scope, so its overrides take.
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          immichSignedInIdsProvider.overrideWith((ref) async => immichSignedIn),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: Consumer(builder: (c, ref, _) => build(c, ref))),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('MediaAddMenu', () {
    testWidgets('lists the adds, a divider, then the scans, and runs the one '
        'chosen', (tester) async {
      await pump(
        tester,
        (_, _) => MediaAddMenu(
          tooltip: 'Add',
          adds: [entry('Add photos'), entry('Add document')],
          scans: [entry('Scan gallery')],
        ),
      );
      await tester.tap(find.byTooltip('Add'));
      await tester.pumpAndSettle();

      expect(find.byType(PopupMenuDivider), findsOneWidget);
      double top(String text) => tester.getTopLeft(find.text(text)).dy;
      expect(top('Add photos'), lessThan(top('Add document')));
      expect(top('Add document'), lessThan(top('Scan gallery')));

      await tester.tap(find.text('Scan gallery'));
      await tester.pumpAndSettle();
      expect(taps, ['Scan gallery']);
    });

    testWidgets('scans alone have no divider', (tester) async {
      await pump(
        tester,
        (_, _) => MediaAddMenu(
          tooltip: 'Add',
          scans: [entry('Scan gallery'), entry('Scan Immich')],
        ),
      );
      await tester.tap(find.byTooltip('Add'));
      await tester.pumpAndSettle();
      expect(find.byType(PopupMenuDivider), findsNothing);
      expect(find.text('Scan Immich'), findsOneWidget);
    });

    testWidgets('one entry is a plain button named for it', (tester) async {
      await pump(
        tester,
        (_, _) => MediaAddMenu(tooltip: 'Add', adds: [entry('Add photos')]),
      );
      expect(find.byType(PopupMenuButton<int>), findsNothing);
      await tester.tap(find.byTooltip('Add photos'));
      expect(taps, ['Add photos']);
    });

    testWidgets('one scan alone shows as that scan, never as an add', (
      tester,
    ) async {
      await pump(
        tester,
        (_, _) => const MediaAddMenu(
          tooltip: 'Add',
          scans: [
            MediaAddEntry(
              label: 'Scan gallery',
              icon: Icon(Icons.image_search),
              onSelected: _noop,
            ),
          ],
        ),
      );
      expect(find.byIcon(Icons.image_search), findsOneWidget);
      expect(find.byIcon(Icons.add_photo_alternate), findsNothing);
      expect(find.byTooltip('Scan gallery'), findsOneWidget);
    });

    testWidgets('no entry is nothing', (tester) async {
      await pump(tester, (_, _) => const MediaAddMenu(tooltip: 'Add'));
      expect(find.byType(IconButton), findsNothing);
      expect(find.byType(PopupMenuButton<int>), findsNothing);
    });
  });

  group('photoServiceScanEntries', () {
    tearDown(() => lightroomUiEnabled = false);

    List<String> labels(List<MediaAddEntry> entries) => [
      for (final e in entries) e.label,
    ];

    testWidgets('offers Immich only where an account has its key', (
      tester,
    ) async {
      late List<MediaAddEntry> without;
      await pump(tester, (context, ref) {
        without = photoServiceScanEntries(context, ref, onImmich: () {});
        return const SizedBox();
      });
      expect(without, isEmpty);

      late List<MediaAddEntry> withKey;
      await pump(tester, (context, ref) {
        withKey = photoServiceScanEntries(context, ref, onImmich: () {});
        return Column(children: [for (final e in withKey) e.icon]);
      }, immichSignedIn: {'im1'});
      expect(labels(withKey), ['Scan Immich for photos']);
      expect(find.byType(ImmichScanIcon), findsOneWidget);
    });

    testWidgets('offers Lightroom only while its UI is enabled and a handler '
        'is given', (tester) async {
      late List<MediaAddEntry> hidden;
      await pump(tester, (context, ref) {
        hidden = photoServiceScanEntries(context, ref, onLightroom: () {});
        return const SizedBox();
      });
      expect(hidden, isEmpty);

      lightroomUiEnabled = true;
      late List<MediaAddEntry> shown;
      late List<MediaAddEntry> noHandler;
      await pump(tester, (context, ref) {
        shown = photoServiceScanEntries(context, ref, onLightroom: () {});
        noHandler = photoServiceScanEntries(context, ref);
        return const SizedBox();
      });
      expect(labels(shown), ['Scan Lightroom']);
      expect(noHandler, isEmpty);
    });
  });
}

void _noop() {}
