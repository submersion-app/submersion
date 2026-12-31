import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_component.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/services/components_index.dart';
import 'package:submersion/features/equipment/figure/domain/figure_composer.dart';
import 'package:submersion/features/equipment/figure/domain/figure_inputs.dart';
import 'package:submersion/features/equipment/figure/domain/figure_model.dart';
import 'package:submersion/features/equipment/figure/domain/figure_zone.dart';

/// An assembly whose root has no place on the body (a camera tray) is drawn
/// through its parts that have one (issue #5922): they wear the assembly's
/// number, and the assembly itself stays in the tray.
void main() {
  EquipmentItem gear(
    String id,
    EquipmentType type, {
    EquipmentStatus status = EquipmentStatus.active,
  }) => EquipmentItem(id: id, name: 'Item $id', type: type, status: status);

  var edgeCount = 0;
  EquipmentComponent edge(String parent, String part, int order) =>
      EquipmentComponent(
        id: 'e${edgeCount++}',
        parentEquipmentId: parent,
        componentEquipmentId: part,
        sortOrder: order,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );

  group('composeFigure with parts drawn for an assembly', () {
    test('a part wears its assembly number and takes its own zone', () {
      final model = composeFigure(const [
        FigureItemInput(id: 'fins', type: EquipmentType.fins, name: 'Fins'),
        FigureItemInput(
          id: 'tray',
          type: EquipmentType.trayHandle,
          name: 'Tray',
        ),
        FigureItemInput(
          id: 'housing',
          type: EquipmentType.housing,
          name: 'Housing',
          partOf: 'tray',
        ),
        FigureItemInput(
          id: 'light',
          type: EquipmentType.videoLight,
          name: 'Light',
          partOf: 'tray',
        ),
      ]);
      expect(model.byId('housing')!.zone, FigureZone.handRight);
      expect(model.byId('light')!.zone, FigureZone.cameraArm);
      expect(model.byId('housing')!.number, 2);
      expect(model.byId('light')!.number, 2);
      expect(model.tray.map((p) => p.item.id), ['tray']);
      expect(model.highestNumber, 2);
    });

    test('a part with no free zone is left out rather than listed', () {
      final model = composeFigure(const [
        FigureItemInput(
          id: 'tray',
          type: EquipmentType.trayHandle,
          name: 'Tray',
        ),
        FigureItemInput(
          id: 'h1',
          type: EquipmentType.housing,
          name: 'Housing 1',
          partOf: 'tray',
        ),
        FigureItemInput(
          id: 'h2',
          type: EquipmentType.housing,
          name: 'Housing 2',
          partOf: 'tray',
        ),
      ]);
      expect(model.byId('h1')!.zone, FigureZone.handRight);
      expect(model.byId('h2'), isNull);
      expect(model.tray.map((p) => p.item.id), ['tray']);
    });

    test('a part of an assembly that is not on the figure is left out', () {
      final model = composeFigure(const [
        FigureItemInput(
          id: 'housing',
          type: EquipmentType.housing,
          name: 'Housing',
          partOf: 'gone',
        ),
      ]);
      expect(model.itemCount, 0);
    });

    test('a part reads as its assembly for selection', () {
      const part = FigureItemInput(
        id: 'housing',
        type: EquipmentType.housing,
        name: 'Housing',
        partOf: 'tray',
      );
      const item = FigureItemInput(
        id: 'tray',
        type: EquipmentType.trayHandle,
        name: 'Tray',
      );
      expect(part.listedId, 'tray');
      expect(item.listedId, 'tray');
    });
  });

  group('figureInputsFromItems for a tray-rooted assembly', () {
    final tray = gear('tray', EquipmentType.trayHandle);
    final housing = gear('housing', EquipmentType.housing);
    final camera = gear('camera', EquipmentType.camera);
    final armA = gear('armA', EquipmentType.floatArm);
    final armB = gear('armB', EquipmentType.floatArm);
    final clamp = gear('clamp', EquipmentType.armClamp);
    final lightA = gear('lightA', EquipmentType.videoLight);
    final lightB = gear('lightB', EquipmentType.videoLight);
    final every = {
      for (final i in [
        tray,
        housing,
        camera,
        armA,
        armB,
        clamp,
        lightA,
        lightB,
      ])
        i.id: i,
    };
    final index = ComponentsIndex.fromRows([
      edge('tray', 'housing', 0),
      edge('housing', 'camera', 0),
      edge('tray', 'armA', 1),
      edge('tray', 'armB', 2),
      edge('tray', 'clamp', 3),
      edge('tray', 'lightA', 4),
      edge('tray', 'lightB', 5),
    ]);

    test('draws the housing and the lights, not the camera or the arms', () {
      final inputs = figureInputsFromItems(
        [gear('fins', EquipmentType.fins), tray],
        components: index,
        itemsById: every,
      );
      final parts = {
        for (final i in inputs)
          if (i.partOf != null) i.id: i.partOf,
      };
      expect(parts, {'housing': 'tray', 'lightA': 'tray', 'lightB': 'tray'});
      final model = composeFigure(inputs);
      expect(model.byId('housing')!.zone, FigureZone.handRight);
      expect(model.byId('lightA')!.zone, FigureZone.cameraArm);
      expect(model.byId('lightB')!.zone, FigureZone.cameraArm);
      expect(model.byId('housing')!.number, model.byId('tray')!.number);
      expect(model.byId('camera'), isNull);
      expect(model.byId('armA'), isNull);
      expect(model.tray.map((p) => p.item.id), ['tray']);
    });

    test('a part the set also lists is drawn once, for its assembly', () {
      final inputs = figureInputsFromItems(
        [tray, housing],
        components: index,
        itemsById: every,
      );
      expect(inputs.where((i) => i.id == 'housing').length, 1);
      expect(inputs.firstWhere((i) => i.id == 'housing').partOf, 'tray');
    });

    test('a part out of service is not drawn', () {
      final inputs = figureInputsFromItems(
        [tray],
        components: index,
        itemsById: {
          ...every,
          'lightA': gear(
            'lightA',
            EquipmentType.videoLight,
            status: EquipmentStatus.lost,
          ),
          'lightB': gear(
            'lightB',
            EquipmentType.videoLight,
            status: EquipmentStatus.retired,
          ),
        },
      );
      expect([
        for (final i in inputs) i.id,
      ], unorderedEquals(['tray', 'housing']));
    });

    test('a tray-type part is walked through to the parts it holds', () {
      final nested = ComponentsIndex.fromRows([
        edge('tray', 'armA', 0),
        edge('armA', 'lightA', 0),
      ]);
      final inputs = figureInputsFromItems(
        [tray],
        components: nested,
        itemsById: every,
      );
      expect(
        {for (final i in inputs) i.id: i.partOf},
        {'tray': null, 'lightA': 'tray'},
      );
    });

    test('an assembly drawn itself keeps its parts folded into it', () {
      final reg = gear('reg', EquipmentType.regulator);
      final second = gear('second', EquipmentType.secondStage);
      final regIndex = ComponentsIndex.fromRows([edge('reg', 'second', 0)]);
      final inputs = figureInputsFromItems(
        [reg],
        components: regIndex,
        itemsById: {'reg': reg, 'second': second},
      );
      expect([for (final i in inputs) i.id], ['reg']);
    });

    test('a carried kit keeps what it holds off the body', () {
      // A save-a-dive bag's spare second stage is carried, not worn: only
      // camera mounts are drawn through their parts.
      for (final type in [
        EquipmentType.bag,
        EquipmentType.tool,
        EquipmentType.other,
        EquipmentType.tankBand,
      ]) {
        final kit = gear('kit', type);
        final spare = gear('spare', EquipmentType.secondStage);
        final inputs = figureInputsFromItems(
          [kit],
          components: ComponentsIndex.fromRows([edge('kit', 'spare', 0)]),
          itemsById: {'kit': kit, 'spare': spare},
        );
        expect([for (final i in inputs) i.id], ['kit'], reason: type.name);
      }
    });

    test('a camera tray does not reach into a kit it holds', () {
      final bag = gear('bag', EquipmentType.bag);
      final spare = gear('spare', EquipmentType.mask);
      final inputs = figureInputsFromItems(
        [tray],
        components: ComponentsIndex.fromRows([
          edge('tray', 'bag', 0),
          edge('bag', 'spare', 0),
          edge('tray', 'lightA', 1),
        ]),
        itemsById: {...every, 'bag': bag, 'spare': spare},
      );
      expect(
        {for (final i in inputs) i.id: i.partOf},
        {'tray': null, 'lightA': 'tray'},
      );
    });
  });
}
