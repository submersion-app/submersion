import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/insights/data/repositories/insights_map_view_repository.dart';
import 'package:submersion/features/insights/domain/map/map_time_range.dart';
import 'package:submersion/features/insights/domain/map/map_view.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_catalogue.dart';
import 'package:submersion/features/insights/presentation/map/views/map_view_menu.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_time_providers.dart';
import 'package:submersion/features/insights/presentation/providers/insights_map_view_providers.dart';

import '../../../../../helpers/global_test_defaults.dart';
import '../../../../../helpers/mock_providers.dart';
import '../../../../../helpers/test_app.dart';

/// Keeps views in memory and answers as the real one does; [broken] fails
/// every write.
class _Views implements InsightsMapViewRepository {
  final rows = <({String id, String name, String config})>[];
  bool broken = false;
  var _next = 0;
  void Function()? changed;

  void _write(void Function() act) {
    if (broken) throw StateError('disk on fire');
    act();
    changed?.call();
  }

  @override
  Future<String> create({
    required String diverId,
    required String name,
    required String config,
  }) async {
    final id = 'v${_next++}';
    _write(() => rows.add((id: id, name: name, config: config)));
    return id;
  }

  void _edit(String id, {String? name, String? config}) {
    final i = rows.indexWhere((r) => r.id == id);
    rows[i] = (
      id: id,
      name: name ?? rows[i].name,
      config: config ?? rows[i].config,
    );
  }

  @override
  Future<void> rename(String id, String name) async =>
      _write(() => _edit(id, name: name));

  @override
  Future<bool> replaceConfig(String id, String config) async {
    if (!rows.any((r) => r.id == id)) return false;
    _write(() => _edit(id, config: config));
    return true;
  }

  @override
  Future<void> delete(String id) async =>
      _write(() => rows.removeWhere((r) => r.id == id));

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The View menu of the Insights map's layers panel, and its dialogs (issue
/// #6431).
void main() {
  const here = MapViewCamera(
    latitude: 12,
    longitude: -68,
    zoom: 9,
    rotation: 15,
  );
  const redSea = MapViewCamera(
    latitude: 27,
    longitude: 34,
    zoom: 7,
    rotation: 0,
  );
  MapViewSetup only(String layer) =>
      normalizeMapViewSetup(MapViewSetup(layers: {layer}, options: const {}));

  late _Views views;
  late List<MapViewCamera> moves;
  setUp(() {
    views = _Views();
    moves = [];
  });

  void store(String name, MapViewSetup setup, {MapViewCamera? camera}) => views
      .rows
      .add((id: name, name: name, config: encodeMapViewConfig(setup, camera)));

  Future<ProviderContainer> pump(
    WidgetTester tester, {
    String? diver = 'me',
    Size size = const Size(360, 800),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          ...await getBaseOverrides(),
          insightsMapViewRepositoryProvider.overrideWithValue(views),
          mapViewDiverProvider.overrideWithValue(diver),
          insightsMapViewsReadProvider.overrideWith((ref, id) {
            views.changed = ref.invalidateSelf;
            final sorted = [...views.rows]
              ..sort(
                (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
              );
            return [
              for (final r in sorted)
                if (decodeMapViewConfig(r.config) case final config?)
                  InsightsMapView(
                    id: r.id,
                    name: r.name,
                    setup: normalizeMapViewSetup(config.setup),
                    camera: config.camera,
                  ),
            ];
          }),
        ],
        child: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          child: MapViewMenu(readCamera: () => here, moveCamera: moves.add),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(tester.element(find.byType(MapViewMenu)));
  }

  final menu = find.byKey(const ValueKey('insights_map_view_menu'));
  String active(WidgetTester tester) => tester
      .widget<Text>(find.byKey(const ValueKey('insights_map_view_active')))
      .data!;
  Finder entry(String text) => find.descendant(
    of: find.byType(PopupMenuItem<VoidCallback>),
    matching: find.text(text),
  );
  Future<void> choose(WidgetTester tester, String text) async {
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(entry(text));
    await tester.pumpAndSettle();
  }

  group('the menu', () {
    testWidgets('names the view the map is on, or says it is on none', (
      tester,
    ) async {
      store('Cells', only('grid'));
      final c = await pump(tester);
      expect(active(tester), 'Default');
      final layers = c.read(enabledInsightsMapLayersProvider.notifier);
      layers.state = {'grid'};
      await tester.pump();
      expect(active(tester), 'Cells');
      layers.state = {'grid', 'photos'};
      await tester.pump();
      expect(active(tester), 'Custom');
    });

    testWidgets('lists the default, the views, then saving and managing', (
      tester,
    ) async {
      store('Zebra', only('grid'));
      store('alps', only('photos'));
      await pump(tester);
      await tester.tap(menu);
      await tester.pumpAndSettle();
      double top(String text) => tester.getTopLeft(entry(text)).dy;
      final order = [
        for (final t in [
          'Default',
          'alps',
          'Zebra',
          'Save current view...',
          'Manage views',
        ])
          top(t),
      ];
      expect(order, orderedEquals([...order]..sort()));
    });

    testWidgets('marks the view the map is on', (tester) async {
      store('Cells', only('grid'));
      final c = await pump(tester);
      Finder marked(String text) => find.descendant(
        of: find.ancestor(
          of: entry(text),
          matching: find.byType(PopupMenuItem<VoidCallback>),
        ),
        matching: find.byIcon(Icons.check),
      );
      for (final (layers, on, off) in [
        ({'sites'}, 'Default', 'Cells'),
        ({'grid'}, 'Cells', 'Default'),
      ]) {
        c.read(enabledInsightsMapLayersProvider.notifier).state = layers;
        await tester.pump();
        await tester.tap(menu);
        await tester.pumpAndSettle();
        expect(marked(on), findsOneWidget, reason: on);
        expect(marked(off), findsNothing, reason: off);
        await tester.tapAt(Offset.zero);
        await tester.pumpAndSettle();
      }
    });

    testWidgets('with no view there is nothing to manage', (tester) async {
      await pump(tester);
      await tester.tap(menu);
      await tester.pumpAndSettle();
      expect(entry('Save current view...'), findsOneWidget);
      expect(entry('Manage views'), findsNothing);
    });

    testWidgets('a view-only browser can switch views and not save one', (
      tester,
    ) async {
      ViewOnlyMode.instance.debugActive = true;
      addTearDown(applyGlobalTestDefaults);
      store('Cells', only('grid'));
      final c = await pump(tester);
      await tester.tap(menu);
      await tester.pumpAndSettle();
      expect(entry('Save current view...'), findsNothing);
      expect(entry('Manage views'), findsNothing);
      await tester.tap(entry('Cells'));
      await tester.pumpAndSettle();
      expect(c.read(enabledInsightsMapLayersProvider), {'grid'});
    });

    testWidgets('picking a view sets the map up, and takes it to the '
        'view\'s place when it has one', (tester) async {
      store('Egypt', only('sites'), camera: redSea);
      store('Cells', only('grid'));
      final c = await pump(tester);
      await choose(tester, 'Egypt');
      // The opening setup somewhere else is still the view picked.
      expect(active(tester), 'Egypt');
      expect(moves, [redSea]);
      await choose(tester, 'Cells');
      expect(c.read(enabledInsightsMapLayersProvider), {'grid'});
      await choose(tester, 'Default');
      expect(active(tester), 'Default');
      expect(c.read(enabledInsightsMapLayersProvider), {'sites'});
      expect(moves, hasLength(1), reason: 'neither has a place');
    });

    testWidgets('a long name is cut', (tester) async {
      final long = 'Every wreck of the northern Red Sea ' * 3;
      store(long, only('grid'));
      final c = await pump(tester, textScale: 2);
      c.read(enabledInsightsMapLayersProvider.notifier).state = {'grid'};
      await tester.pumpAndSettle();
      expect(active(tester), long);
      await tester.tap(menu);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('saving', () {
    final name = find.byKey(const ValueKey('insights_map_view_saveName'));
    final save = find.byKey(const ValueKey('insights_map_view_saveButton'));
    final place = find.byKey(const ValueKey('insights_map_view_rememberPlace'));

    Future<void> saveAs(WidgetTester tester, String text) async {
      await choose(tester, 'Save current view...');
      await tester.enterText(name, text);
      await tester.tap(save);
      await tester.pumpAndSettle();
    }

    testWidgets('keeps the setup and where the map looks, and the map is '
        'then on the view', (tester) async {
      final c = await pump(tester);
      c.read(enabledInsightsMapLayersProvider.notifier).state = {'grid'};
      final range = MapTimeRange(
        DateTime.utc(2019),
        DateTime.utc(2019, 12, 31),
      );
      c.read(insightsMapTimeRangeProvider.notifier).state = range;
      await saveAs(tester, '  Red Sea wrecks ');
      expect(find.byType(AlertDialog), findsNothing);
      final row = views.rows.single;
      expect(row.name, 'Red Sea wrecks');
      final config = decodeMapViewConfig(row.config)!;
      expect(config.setup.layers, {'grid'});
      expect(config.setup.time, range);
      expect(config.camera, here);
      expect(active(tester), 'Red Sea wrecks');
    });

    testWidgets('with the switch off leaves out where the map looks', (
      tester,
    ) async {
      await pump(tester);
      await choose(tester, 'Save current view...');
      await tester.tap(place);
      await tester.enterText(name, 'Anywhere');
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(decodeMapViewConfig(views.rows.single.config)!.camera, isNull);
    });

    testWidgets('a name that is missing or too long is refused, and said', (
      tester,
    ) async {
      await pump(tester);
      await saveAs(tester, '   ');
      expect(find.text('Enter a name'), findsOneWidget);
      await tester.enterText(name, 'x' * 61);
      await tester.pump();
      expect(find.text('Enter a name'), findsNothing);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.text('Use 60 characters or fewer'), findsOneWidget);
      expect(views.rows, isEmpty);
    });

    testWidgets('over a name in use asks first, and replaces that view', (
      tester,
    ) async {
      store('Cells', only('grid'));
      final c = await pump(tester);
      c.read(enabledInsightsMapLayersProvider.notifier).state = {'photos'};
      await saveAs(tester, 'cells');
      expect(
        find.text('A view named "Cells" already exists. Replace it?'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel').last);
      await tester.pumpAndSettle();
      expect(decodeMapViewConfig(views.rows.single.config)!.setup.layers, {
        'grid',
      });
      await tester.tap(save);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('insights_map_view_replaceButton')),
      );
      await tester.pumpAndSettle();
      final row = views.rows.single;
      expect((row.id, row.name), ('Cells', 'Cells'));
      expect(decodeMapViewConfig(row.config)!.setup.layers, {'photos'});
    });

    testWidgets('over a view another device deleted meanwhile saves it '
        'anew', (tester) async {
      store('Cells', only('grid'));
      final c = await pump(tester);
      c.read(enabledInsightsMapLayersProvider.notifier).state = {'photos'};
      await saveAs(tester, 'Cells');
      // Gone under the question, before the menu has heard of it.
      views.rows.clear();
      await tester.tap(
        find.byKey(const ValueKey('insights_map_view_replaceButton')),
      );
      await tester.pumpAndSettle();
      final row = views.rows.single;
      expect(row.name, 'Cells');
      expect(decodeMapViewConfig(row.config)!.setup.layers, {'photos'});
    });

    testWidgets('that fails says so and keeps the dialog, to try again', (
      tester,
    ) async {
      await pump(tester);
      views.broken = true;
      await saveAs(tester, 'Reefs');
      expect(
        find.text('The view could not be saved. Try again.'),
        findsOneWidget,
      );
      views.broken = false;
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(views.rows.single.name, 'Reefs');
    });

    testWidgets('fits a small phone at twice the text size', (tester) async {
      await pump(tester, size: const Size(360, 640), textScale: 2);
      await choose(tester, 'Save current view...');
      expect(tester.takeException(), isNull);
    });
  });

  group('managing', () {
    final rename = find.byKey(const ValueKey('insights_map_view_renameName'));
    final apply = find.byKey(const ValueKey('insights_map_view_renameButton'));
    Finder inRow(String id, IconData icon) => find.descendant(
      of: find.byKey(ValueKey('insights_map_view_row_$id')),
      matching: find.byIcon(icon),
    );

    testWidgets('renames a view and nothing else of it', (tester) async {
      store('Cells', only('grid'));
      store('Reefs', only('photos'));
      await pump(tester);
      final config = views.rows.first.config;
      await choose(tester, 'Manage views');
      await tester.tap(inRow('Cells', Icons.edit_outlined));
      await tester.pumpAndSettle();
      await tester.enterText(rename, 'reefs');
      await tester.tap(apply);
      await tester.pumpAndSettle();
      expect(find.text('Another view has this name'), findsOneWidget);
      await tester.enterText(rename, 'CELLS');
      await tester.tap(apply);
      await tester.pumpAndSettle();
      expect(views.rows.first, (id: 'Cells', name: 'CELLS', config: config));
      expect(find.text('CELLS'), findsOneWidget);
    });

    testWidgets('asks before deleting', (tester) async {
      store('Cells', only('grid'));
      await pump(tester);
      await choose(tester, 'Manage views');
      await tester.tap(inRow('Cells', Icons.delete_outline));
      await tester.pumpAndSettle();
      expect(find.text('Delete view?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(views.rows, hasLength(1));
      await tester.tap(inRow('Cells', Icons.delete_outline));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('insights_map_view_deleteButton')),
      );
      await tester.pumpAndSettle();
      expect(views.rows, isEmpty);
    });

    testWidgets('a delete that fails says so and keeps the view', (
      tester,
    ) async {
      store('Cells', only('grid'));
      await pump(tester);
      await choose(tester, 'Manage views');
      views.broken = true;
      await tester.tap(inRow('Cells', Icons.delete_outline));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('insights_map_view_deleteButton')),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('The view could not be deleted. Try again.'),
        findsOneWidget,
      );
      expect(inRow('Cells', Icons.delete_outline), findsOneWidget);
    });
  });
}
