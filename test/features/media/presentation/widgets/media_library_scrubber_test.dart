import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/media/data/services/media_source_resolver_registry.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_library_filter.dart';
import 'package:submersion/features/media/domain/entities/media_scrubber_entry.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/services/media_source_resolver.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/domain/value_objects/verify_result.dart';
import 'package:submersion/features/media/presentation/pages/media_library_view.dart';
import 'package:submersion/features/media/presentation/providers/media_learned_aspect_provider.dart';
import 'package:submersion/features/media/presentation/providers/media_library_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_scrubber_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_thumbnail_scale_provider.dart';
import 'package:submersion/features/media/presentation/widgets/media_library_grid.dart';
import 'package:submersion/features/settings/data/repositories/app_settings_repository.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/list_scrubber/list_scrubber.dart';

import '../support/media_widget_harness.dart';

/// The Library gets the Dives list's scrubber, reaching the whole library
/// (issue #5449).
class _UnavailableResolver implements MediaSourceResolver {
  @override
  MediaSourceType get sourceType => MediaSourceType.localFile;
  @override
  bool canResolveOnThisDevice(MediaItem item) => true;
  @override
  Future<MediaSourceData> resolve(MediaItem item) async =>
      const UnavailableData(kind: UnavailableKind.notFound);
  @override
  Future<MediaSourceData> resolveThumbnail(
    MediaItem item, {
    required Size target,
  }) => resolve(item);
  @override
  Future<VerifyResult> verify(MediaItem item) async => VerifyResult.available;
}

class _FakeSettingsRepo extends AppSettingsRepository {
  final Map<String, String> values = {};

  @override
  Future<String?> getRawSetting(String key) async => values[key];

  @override
  Future<void> setRawSetting(String key, String value) async {
    values[key] = value;
  }
}

const _cursor = MediaLibraryCursor(sortKey: 0, id: 'cursor');

/// The library of [all] rows, the first [loaded] of them loaded.
class _Library extends StateNotifier<MediaLibraryState>
    implements MediaLibraryNotifier {
  _Library(this.all, int loaded)
    : super(
        MediaLibraryState(
          entries: all.take(loaded).toList(),
          nextCursor: loaded < all.length ? _cursor : null,
          revision: 1,
        ),
      );

  final List<MediaLibraryEntry> all;
  final throughCalls = <(String, int)>[];

  /// When set, a load-through waits for it.
  Completer<void>? gate;

  @override
  Future<void> loadFirstPage() async {}

  @override
  Future<void> loadMore() async {}

  @override
  Future<bool> loadThrough(String id, {required int targetIndex}) async {
    throughCalls.add((id, targetIndex));
    await gate?.future;
    final end = math.min(all.length, targetIndex + 61);
    state = MediaLibraryState(
      entries: all.sublist(0, end),
      nextCursor: end < all.length ? _cursor : null,
      revision: state.revision,
    );
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _sites = ['Blue Hole', 'Salt Pier', 'La Machaca', 'Cenote Dos Ojos'];

/// Photo [i] of [count]: five a dive, newest first, each a day apart.
DateTime _takenAt(int i) =>
    DateTime.utc(2026, 6, 1).subtract(Duration(days: i));
int _dive(int i, int count) => (count - i - 1) ~/ 5 + 1;

List<MediaLibraryEntry> _rows(int count) => [
  for (var i = 0; i < count; i++)
    MediaLibraryEntry(
      item: MediaItem(
        id: 'm$i',
        diveId: 'dive${_dive(i, count)}',
        mediaType: MediaType.photo,
        sourceType: MediaSourceType.localFile,
        filePath: p.join(Directory.systemTemp.path, 'm$i'),
        localPath: p.join(Directory.systemTemp.path, 'm$i'),
        takenAt: _takenAt(i),
        createdAt: _takenAt(i),
        updatedAt: _takenAt(i),
      ),
      diveNumber: _dive(i, count),
      diveDateTime: _takenAt(i),
      siteName: _sites[_dive(i, count) % _sites.length],
    ),
];

List<MediaScrubberEntry> _index(List<MediaLibraryEntry> rows) => [
  for (final row in rows)
    MediaScrubberEntry(
      id: row.item.id,
      takenAt: row.item.takenAt,
      isFavorite: row.item.isFavorite,
      diveId: row.item.diveId,
      diveNumber: row.diveNumber,
      diveDateTime: row.diveDateTime,
      siteName: row.siteName,
    ),
];

void main() {
  const units = UnitFormatter(AppSettings());

  setUpAll(() => initializeDateFormatting('en'));

  late _Library library;

  /// [index] null serves an index of every row; [stale] serves one read for
  /// another notifier.
  Widget host({
    required int count,
    int loaded = 60,
    List<MediaScrubberEntry>? index,
    bool stale = false,
    double width = 1100,
  }) {
    final rows = _rows(count);
    library = _Library(rows, loaded);
    final entries = index ?? _index(rows);
    return ProviderScope(
      overrides: [
        mediaLibraryNotifierProvider.overrideWith((ref) => library),
        mediaScrubberIndexProvider.overrideWith((ref) async {
          ref.watch(mediaLibraryNotifierProvider.select((s) => s.revision));
          return MediaScrubberIndex(
            entries: count < mediaScrubberMinEntries ? const [] : entries,
            source: stale
                ? _Library(const [], 0)
                : ref.read(mediaLibraryNotifierProvider.notifier),
          );
        }),
        appSettingsRepositoryProvider.overrideWithValue(_FakeSettingsRepo()),
        mediaAspectCacheRepositoryProvider.overrideWithValue(
          FakeAspectCacheRepository(),
        ),
        mediaSourceResolverRegistryProvider.overrideWithValue(
          MediaSourceResolverRegistry({
            MediaSourceType.localFile: _UnavailableResolver(),
          }),
        ),
        sitesProvider.overrideWith((ref) async => []),
        allTripsProvider.overrideWith((ref) async => []),
      ],
      child: const MaterialApp(
        locale: Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: MediaLibraryView()),
      ),
    );
  }

  Future<void> open(
    WidgetTester tester, {
    required int count,
    int loaded = 60,
    bool stale = false,
    double width = 1100,
    IconData? mode,
  }) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      host(count: count, loaded: loaded, stale: stale, width: width),
    );
    await tester.pumpAndSettle();
    if (mode != null) {
      await tester.tap(find.byIcon(mode));
      await tester.pumpAndSettle();
    }
  }

  ScrollPosition position(WidgetTester tester) =>
      tester.state<ScrollableState>(find.byType(Scrollable).last).position;

  double opacity(WidgetTester tester) => tester
      .widget<AnimatedOpacity>(
        find.ancestor(
          of: find.byKey(ListScrubber.thumbKey),
          matching: find.byType(AnimatedOpacity),
        ),
      )
      .opacity;

  String shownValue(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(ListScrubber.currentValueKey)).data!;

  Finder tile(String id) => find.byWidgetPredicate(
    (w) => w is MediaLibraryTile && w.entry.item.id == id,
  );

  Future<void> hoverEdge(WidgetTester tester) async {
    final area = tester.getRect(find.byType(ListScrubber));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset(area.right - 4, area.center.dy));
    addTearDown(mouse.removePointer);
    await tester.pumpAndSettle();
  }

  /// Drags the thumb [dy] down and holds it there. The thumb takes a
  /// pointer only while it shows, so a nudge of the list shows it first, as
  /// a diver's scroll would.
  Future<TestGesture> dragThumb(WidgetTester tester, double dy) async {
    final list = position(tester);
    list.jumpTo(list.pixels + 1);
    await tester.pump();
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(ListScrubber.thumbKey)),
    );
    await gesture.moveBy(const Offset(0, 20));
    await gesture.moveBy(Offset(0, dy - 20));
    await tester.pump();
    return gesture;
  }

  int slotOfValue(String value, int count) {
    for (var i = 0; i < count; i++) {
      if (units.formatDate(_takenAt(i)) == value) return i;
    }
    return -1;
  }

  for (final width in [1100.0, 400.0]) {
    testWidgets('hovering the end edge shows the thumb at $width px', (
      tester,
    ) async {
      await open(tester, count: 600, width: width);
      expect(find.byKey(ListScrubber.thumbKey), findsOneWidget);
      await hoverEdge(tester);
      expect(opacity(tester), 1);
      await tester.pump(ListScrubber.idleHide);
    });
  }

  testWidgets('a small library has no scrubber', (tester) async {
    await open(tester, count: 10, loaded: 10);
    expect(find.byKey(ListScrubber.thumbKey), findsNothing);
  });

  testWidgets('an index read for another query shows no scrubber', (
    tester,
  ) async {
    await open(tester, count: 600, stale: true);
    expect(find.byKey(ListScrubber.thumbKey), findsNothing);
  });

  testWidgets('a drag names the photo under the thumb and its dive', (
    tester,
  ) async {
    await open(tester, count: 600);
    // ignore: avoid_print
    final gesture = await dragThumb(tester, 40);
    final value = shownValue(tester);
    final slot = slotOfValue(value, 600);
    expect(slot, greaterThan(0));
    final dive = _dive(slot, 600);
    expect(
      find.text('#$dive · ${_sites[dive % _sites.length]}'),
      findsOneWidget,
    );
    await gesture.up();
    await tester.pumpAndSettle();
    await tester.pump(ListScrubber.idleHide);
  });

  testWidgets('a drop past the loaded photos loads through it and shows it '
      'at the top', (tester) async {
    await open(tester, count: 600);
    library.gate = Completer<void>();
    final gesture = await dragThumb(tester, 400);
    final slot = slotOfValue(shownValue(tester), 600);
    expect(slot, greaterThanOrEqualTo(60));
    await gesture.up();
    await tester.pump();

    expect(library.throughCalls, [('m$slot', slot)]);
    expect(find.text('Loading'), findsWidgets);

    library.gate!.complete();
    await tester.pumpAndSettle();
    final top = tester.getTopLeft(find.byType(Scrollable).last).dy;
    // The padding above the gallery scrolls away with it.
    expect(tester.getTopLeft(tile('m$slot')).dy, closeTo(top, 1));
    await tester.pump(ListScrubber.idleHide);
  });

  // Rows hold several photos, so a drop must land on the photo's row, not
  // part way down it.
  for (final dy in [300.0, 330.0, 360.0, 410.0, 460.0]) {
    testWidgets('a drop past the loaded photos ${dy}px down lands its row '
        'flush at the top', (tester) async {
      await open(tester, count: 600);
      final gesture = await dragThumb(tester, dy);
      final slot = slotOfValue(shownValue(tester), 600);
      expect(slot, greaterThanOrEqualTo(60));
      await gesture.up();
      await tester.pumpAndSettle();
      final top = tester.getTopLeft(find.byType(Scrollable).last).dy;
      expect(tester.getTopLeft(tile('m$slot')).dy, closeTo(top, 1));
      await tester.pump(ListScrubber.idleHide);
    });
  }

  testWidgets('a drop on a loaded photo off screen brings it fully into '
      'view', (tester) async {
    await open(tester, count: 600, loaded: 600);
    final gesture = await dragThumb(tester, 60);
    final slot = slotOfValue(shownValue(tester), 600);
    // Scroll away so the dropped photo is off screen, then drop.
    position(tester).jumpTo(0);
    await gesture.up();
    await tester.pumpAndSettle();
    final view = tester.getRect(find.byType(Scrollable).last);
    final photo = tester.getRect(tile('m$slot'));
    expect(photo.top, greaterThanOrEqualTo(view.top - 0.5));
    expect(photo.bottom, lessThanOrEqualTo(view.bottom + 0.5));
    expect(library.throughCalls, isEmpty);
    await tester.pump(ListScrubber.idleHide);
  });

  testWidgets('By dive names the group, and a drop past the loaded photos '
      'lands its photo, or its header for a group\'s first, at the top', (
    tester,
  ) async {
    await open(tester, count: 600, mode: Icons.scuba_diving);
    final gesture = await dragThumb(tester, 400);
    final value = shownValue(tester);
    expect(value, startsWith('#'));
    await gesture.up();
    await tester.pumpAndSettle();

    final (id, slot) = library.throughCalls.single;
    final dive = _dive(slot, 600);
    expect(value, '#$dive · ${_sites[dive % _sites.length]}');
    final top = tester.getTopLeft(find.byType(Scrollable).last).dy;
    // Five photos a dive, newest first: a group starts every fifth photo.
    final landed = slot % 5 == 0 ? find.text(value).first : tile(id);
    expect(tester.getTopLeft(landed).dy, closeTo(top, 8));
    await tester.pump(ListScrubber.idleHide);
  });

  testWidgets('Timeline names the day', (tester) async {
    await open(tester, count: 600, loaded: 600, mode: Icons.calendar_month);
    final gesture = await dragThumb(tester, 120);
    expect(slotOfValue(shownValue(tester), 600), isNonNegative);
    await gesture.up();
    await tester.pumpAndSettle();
    await tester.pump(ListScrubber.idleHide);
  });

  testWidgets('in selection mode the scrubber shows and a drop selects '
      'nothing', (tester) async {
    await open(tester, count: 600);
    await tester.tap(find.byKey(const ValueKey('enter_selection')));
    await tester.pumpAndSettle();
    expect(find.byKey(ListScrubber.thumbKey), findsOneWidget);
    final gesture = await dragThumb(tester, 30);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(
      tester
          .widgetList<MediaLibraryTile>(find.byType(MediaLibraryTile))
          .where((t) => t.selected),
      isEmpty,
    );
    await tester.pump(ListScrubber.idleHide);
  });

  testWidgets('on iOS the status bar tap still scrolls the library to the '
      'top', (tester) async {
    tester.view.padding = const FakeViewPadding(top: 40);
    addTearDown(tester.view.resetPadding);
    await open(tester, count: 600, loaded: 600);
    position(tester).jumpTo(3000);
    await tester.pump();
    // The engine reports a status-bar tap to the Scaffold directly.
    tester
        .state<ScaffoldState>(find.byType(Scaffold).first)
        .handleStatusBarTap();
    await tester.pumpAndSettle();
    expect(position(tester).pixels, 0);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('Ctrl + wheel still resizes with the scrubber in place', (
    tester,
  ) async {
    await open(tester, count: 600, loaded: 600);
    expect(find.byKey(ListScrubber.thumbKey), findsOneWidget);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MediaLibraryView)),
    );
    container.read(mediaThumbnailScaleProvider.notifier).setStep(3);
    await tester.pumpAndSettle();
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    pointer.hover(tester.getCenter(find.byType(MediaLibraryTile).first));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, -100)));
    await tester.pumpAndSettle();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(container.read(mediaThumbnailScaleProvider).step, 4);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
