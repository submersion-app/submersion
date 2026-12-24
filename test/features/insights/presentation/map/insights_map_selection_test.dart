import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_frame_points.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_layer.dart';
import 'package:submersion/features/insights/presentation/map/insights_map_selection.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

class _Layer extends InsightsMapLayer {
  const _Layer(this.id, this.points);

  @override
  final String id;
  final List<LatLng>? points;

  @override
  InsightsMapLayerGroup get group => InsightsMapLayerGroup.yourDives;
  @override
  bool get onByDefault => false;
  @override
  int get drawOrder => 0;
  @override
  String title(AppLocalizations l10n) => id;
  @override
  Widget buildMapLayer(BuildContext context) => const SizedBox.shrink();
  @override
  List<LatLng>? watchFramePoints(WidgetRef ref) => points;
}

class _CardLayer extends _Layer {
  const _CardLayer() : super('cards', const []);

  @override
  Widget buildSelectionCard(BuildContext context, String key) =>
      Text('one $key');

  @override
  Widget buildGroupCard(BuildContext context, List<String> keys) =>
      Text('group ${keys.join(',')}');
}

void main() {
  group('selection', () {
    test('toggle selects, then clears the same mark', () {
      final first = toggledMapSelection(null, 'photos', 'p1');
      expect(first, const InsightsMapSelection('photos', 'p1'));
      expect(toggledMapSelection(first, 'photos', 'p1'), isNull);
    });

    test('toggle on another mark replaces the selection', () {
      const current = InsightsMapSelection('photos', 'p1');
      expect(
        toggledMapSelection(current, 'sites', 'a'),
        const InsightsMapSelection('sites', 'a'),
      );
      expect(
        toggledMapSelection(current, 'photos', 'p2'),
        const InsightsMapSelection('photos', 'p2'),
      );
    });

    test('isMapItemSelected is true only for its own layer and key', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.read(selectedMapItemProvider.notifier).state =
          const InsightsMapSelection('photos', 'a');
      expect(container.read(isMapItemSelected('photos', 'a')), isTrue);
      expect(container.read(isMapItemSelected('sites', 'a')), isFalse);
      expect(container.read(isMapItemSelected('photos', 'b')), isFalse);
    });

    testWidgets('toggleMapSelection writes the provider from a widget', (
      tester,
    ) async {
      late WidgetRef captured;
      await tester.pumpWidget(
        ProviderScope(
          child: Consumer(
            builder: (context, ref, _) {
              captured = ref;
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      toggleMapSelection(captured, 'trips', 't1');
      expect(
        captured.read(selectedMapItemProvider),
        const InsightsMapSelection('trips', 't1'),
      );
      toggleMapSelection(captured, 'trips', 't1');
      expect(captured.read(selectedMapItemProvider), isNull);
    });

    test('a group is the same group whatever order its members come in', () {
      final group = InsightsMapSelection.group('photos', const ['a', 'b', 'c']);
      expect(group.isGroup, isTrue);
      expect(group.members, ['a', 'b', 'c']);
      expect(
        group,
        InsightsMapSelection.group('photos', const ['c', 'a', 'b']),
      );
      expect(
        group.hashCode,
        InsightsMapSelection.group('photos', const ['c', 'a', 'b']).hashCode,
      );
      expect(
        group,
        isNot(InsightsMapSelection.group('photos', const ['a', 'b', 'd'])),
      );
      expect(
        group,
        isNot(InsightsMapSelection.group('photos', const ['a', 'b'])),
      );
      expect(
        group,
        isNot(InsightsMapSelection.group('sites', const ['a', 'b', 'c'])),
      );
    });

    test('a single mark is no group, and no mark is selected by a group', () {
      const one = InsightsMapSelection('photos', 'a');
      expect(one.isGroup, isFalse);
      expect(one.members, isEmpty);

      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.read(selectedMapItemProvider.notifier).state =
          InsightsMapSelection.group('photos', const ['a', 'b']);
      expect(container.read(isMapItemSelected('photos', 'a')), isFalse);
      expect(
        container.read(isMapGroupSelected('photos', const ['b', 'a'])),
        isTrue,
      );
      expect(
        container.read(isMapGroupSelected('photos', const ['a'])),
        isFalse,
      );
      expect(
        container.read(isMapGroupSelected('sites', const ['a', 'b'])),
        isFalse,
      );
    });

    testWidgets('a tap on a group selects it, a second closes it, and its '
        'mark is told which', (tester) async {
      late WidgetRef captured;
      final drawn = <bool>[];
      await tester.pumpWidget(
        ProviderScope(
          child: Consumer(
            builder: (context, ref, _) {
              captured = ref;
              return MapGroupSelected(
                layerId: 'photos',
                keys: const ['a', 'b'],
                builder: (context, selected) {
                  drawn.add(selected);
                  return const SizedBox.shrink();
                },
              );
            },
          ),
        ),
      );
      expect(drawn.last, isFalse);

      toggleMapGroupSelection(captured, 'photos', const ['b', 'a']);
      await tester.pump();
      expect(
        captured.read(selectedMapItemProvider),
        InsightsMapSelection.group('photos', const ['a', 'b']),
      );
      expect(drawn.last, isTrue);

      toggleMapGroupSelection(captured, 'photos', const ['a', 'b']);
      await tester.pump();
      expect(captured.read(selectedMapItemProvider), isNull);
      expect(drawn.last, isFalse);
    });

    testWidgets('a layer answers a group with its group card and a mark '
        'with its own', (tester) async {
      const layer = _CardLayer();
      late BuildContext context;
      await tester.pumpWidget(
        Builder(
          builder: (c) {
            context = c;
            return const SizedBox.shrink();
          },
        ),
      );
      expect(
        (layer.buildCardFor(context, const InsightsMapSelection('cards', 'a'))!
                as Text)
            .data,
        'one a',
      );
      expect(
        (layer.buildCardFor(
                  context,
                  InsightsMapSelection.group('cards', const ['a', 'b']),
                )!
                as Text)
            .data,
        'group a,b',
      );
      // A layer with no group card shows none.
      expect(
        const _Layer('plain', []).buildCardFor(
          context,
          InsightsMapSelection.group('plain', const ['a', 'b']),
        ),
        isNull,
      );
    });

    testWidgets('a selection whose key is gone clears itself', (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.read(selectedMapItemProvider.notifier).state =
          const InsightsMapSelection('photos', 'gone');
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const ClearMapSelection(),
        ),
      );
      await tester.pump();
      expect(container.read(selectedMapItemProvider), isNull);
    });
  });

  group('frame points', () {
    Future<EnabledFramePoints> union(
      WidgetTester tester,
      List<InsightsMapLayer> layers,
    ) async {
      late EnabledFramePoints result;
      await tester.pumpWidget(
        ProviderScope(
          child: Consumer(
            builder: (context, ref, _) {
              result = watchEnabledFramePoints(ref, layers);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      return result;
    }

    testWidgets('is the union of the layers that are on', (tester) async {
      final points = await union(tester, const [
        _Layer('a', [LatLng(1, 2)]),
        _Layer('b', [LatLng(3, 4), LatLng(5, 6)]),
      ]);
      expect(points.ready, const [LatLng(1, 2), LatLng(3, 4), LatLng(5, 6)]);
      expect(points.pending, isFalse);
    });

    testWidgets('keeps what has loaded while another layer is loading', (
      tester,
    ) async {
      final points = await union(tester, const [
        _Layer('a', [LatLng(1, 2)]),
        _Layer('b', null),
      ]);
      expect(points.ready, const [LatLng(1, 2)]);
      expect(points.pending, isTrue);
    });

    testWidgets('is empty and settled with no layers on', (tester) async {
      final points = await union(tester, const []);
      expect(points.ready, isEmpty);
      expect(points.pending, isFalse);
    });
  });
}
