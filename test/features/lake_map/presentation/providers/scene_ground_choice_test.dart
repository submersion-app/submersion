import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/application/lake_tile_providers.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/presentation/lake_map_availability.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_site_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/scene_ground.dart';
import 'package:submersion/features/lake_map/presentation/providers/scene_ground_choice.dart';
import 'package:submersion/features/lake_map/presentation/providers/sea_terrain_providers.dart';

import '../lake_map_fixtures.dart';

const place = GeoPoint(12.151, -68.299);
const sea = SeaGround(place);

void main() {
  final water = lakeWater();
  // What each question was asked, in order.
  final asked = <String>[];
  setUp(asked.clear);

  ProviderContainer container({
    LakeWater? lake,
    SeaGround? ground = sea,
    Future<LakeWater?> Function()? lakeAnswer,
    Future<SeaGround?> Function()? seaAnswer,
    bool lakeMap = true,
    bool seaTerrain = true,
  }) {
    final c = ProviderContainer(
      overrides: [
        lakeMapOfferedProvider.overrideWithValue(lakeMap),
        seaTerrainOfferedProvider.overrideWithValue(seaTerrain),
        lakeNetworkProvider.overrideWith((ref) => const Stream.empty()),
        // What a lake's miss is weighed against.
        lakeCoverage(lakeManifest()),
        offlineLakeCopyProvider.overrideWith((ref, id) async => null),
        siteLakeProvider.overrideWith((ref, id) {
          asked.add('lake of $id');
          return lakeAnswer?.call() ?? Future.value(lake);
        }),
        positionLakeProvider.overrideWith((ref, position) {
          asked.add('lake at a position');
          return lakeAnswer?.call() ?? Future.value(lake);
        }),
        siteSeaGroundProvider.overrideWith((ref, id) {
          asked.add('sea of $id');
          return seaAnswer?.call() ?? Future.value(ground);
        }),
        seaGroundAtProvider.overrideWith((ref, position) {
          asked.add('sea at a position');
          return seaAnswer?.call() ?? Future.value(ground);
        }),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  /// What the site stands on once everything it asks has answered.
  Future<AsyncValue<SceneGround?>> ofSite(ProviderContainer c) async {
    c.listen(siteSceneGroundProvider('s1'), (_, _) {});
    await pumpEventQueue();
    return c.read(siteSceneGroundProvider('s1'));
  }

  Future<AsyncValue<SceneGround?>> ofPosition(ProviderContainer c) async {
    c.listen(positionSceneGroundProvider(place), (_, _) {});
    await pumpEventQueue();
    return c.read(positionSceneGroundProvider(place));
  }

  group('a site', () {
    test(
      'in a pack lake stands on the lake, and the sea is not asked',
      () async {
        final ground = await ofSite(container(lake: water));
        expect(ground.value, LakeGround(water));
        expect(asked, ['lake of s1']);
      },
    );

    test('in a lake whose terrain could not be loaded stands on its sea '
        'terrain', () async {
      final c = container(lake: water);
      expect((await ofSite(c)).value, LakeGround(water));
      c
          .read(lakeTerrainMissNotifierProvider(water.id).notifier)
          .report(water, blank: false);
      await pumpEventQueue();
      expect(c.read(siteSceneGroundProvider('s1')).value, sea);
      expect(asked, ['lake of s1', 'sea of s1']);
    });

    test('outside every pack lake stands on its sea terrain, or on nothing '
        'where it has none', () async {
      expect((await ofSite(container())).value, sea);
      expect(asked, ['lake of s1', 'sea of s1']);
      final none = await ofSite(container(ground: null));
      expect(none.hasValue, isTrue);
      expect(none.value, isNull);
    });

    test('with sea terrain off stands on nothing outside a lake, and the '
        'sea is not asked', () async {
      final ground = await ofSite(container(seaTerrain: false));
      expect(ground.hasValue, isTrue);
      expect(ground.value, isNull);
      expect(asked, ['lake of s1']);
    });

    test('where the build has no lake map, or the device cannot draw it, '
        'nothing is asked at all', () async {
      final noMap = await ofSite(container(lake: water, lakeMap: false));
      expect(noMap.hasValue, isTrue);
      expect(noMap.value, isNull);
      final cannotDraw = container(lake: water);
      cannotDraw.read(lakeRendererUnsupportedProvider.notifier).state = true;
      final ground = await ofSite(cannotDraw);
      expect(ground.hasValue, isTrue);
      expect(ground.value, isNull);
      expect(asked, isEmpty);
    });

    test('is not known while its lake, and then its sea ground, are not '
        'known', () async {
      final lakeKnown = Completer<LakeWater?>();
      final seaKnown = Completer<SeaGround?>();
      final c = container(
        lakeAnswer: () => lakeKnown.future,
        seaAnswer: () => seaKnown.future,
      );
      expect((await ofSite(c)).hasValue, isFalse);
      expect(asked, ['lake of s1'], reason: 'one question at a time');
      lakeKnown.complete(null);
      await pumpEventQueue();
      expect(c.read(siteSceneGroundProvider('s1')).hasValue, isFalse);
      seaKnown.complete(sea);
      await pumpEventQueue();
      expect(c.read(siteSceneGroundProvider('s1')).value, sea);
    });

    test('keeps its ground while its lake is read again', () async {
      Completer<LakeWater?>? again;
      final c = container(
        lakeAnswer: () => again?.future ?? Future.value(water),
      );
      expect((await ofSite(c)).value, LakeGround(water));
      again = Completer();
      c.invalidate(siteLakeProvider('s1'));
      await pumpEventQueue();
      expect(asked, ['lake of s1', 'lake of s1'], reason: 'read again');
      expect(c.read(siteSceneGroundProvider('s1')).value, LakeGround(water));
      again.complete(water);
    });

    test('keeps its sea ground while that is asked again', () async {
      Completer<SeaGround?>? again;
      final c = container(seaAnswer: () => again?.future ?? Future.value(sea));
      expect((await ofSite(c)).value, sea);
      again = Completer();
      c.invalidate(siteSeaGroundProvider('s1'));
      await pumpEventQueue();
      expect(asked.where((q) => q == 'sea of s1'), hasLength(2));
      expect(c.read(siteSceneGroundProvider('s1')).value, sea);
      again.complete(sea);
    });

    test(
      'stands on nothing, and waits for nothing, when a question fails',
      () async {
        // Neither question fails in the app; a failure must not leave a host
        // on its spinner.
        final noLake = await ofSite(
          container(lakeAnswer: () => Future.error(StateError('lake'))),
        );
        expect(noLake.hasValue, isTrue);
        expect(noLake.value, sea, reason: 'no lake known: the sea is asked');
        final neither = await ofSite(
          container(seaAnswer: () => Future.error(StateError('sea'))),
        );
        expect(neither.hasValue, isTrue);
        expect(neither.value, isNull);
      },
    );
  });

  group('a position', () {
    test('asks the same, in the same order', () async {
      expect(
        (await ofPosition(container(lake: water))).value,
        LakeGround(water),
      );
      expect(asked, ['lake at a position']);
      asked.clear();
      expect((await ofPosition(container())).value, sea);
      expect(asked, ['lake at a position', 'sea at a position']);
      asked.clear();
      final ground = await ofPosition(container(seaTerrain: false));
      expect(ground.hasValue, isTrue);
      expect(ground.value, isNull);
      expect(asked, ['lake at a position']);
      final none = await ofPosition(container(ground: null));
      expect(none.hasValue, isTrue);
      expect(none.value, isNull);
    });

    test('in a lake whose terrain could not be loaded stands on its sea '
        'terrain', () async {
      final c = container(lake: water);
      expect((await ofPosition(c)).value, LakeGround(water));
      c
          .read(lakeTerrainMissNotifierProvider(water.id).notifier)
          .report(water, blank: false);
      await pumpEventQueue();
      expect(c.read(positionSceneGroundProvider(place)).value, sea);
    });
  });
}
