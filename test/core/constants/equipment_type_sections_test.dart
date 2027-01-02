import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/equipment_detail_sections.dart';
import 'package:submersion/core/constants/equipment_type_sections.dart';

const _mask = EquipmentType.mask;
const _clocks = EquipmentDetailSectionId.serviceClocks;
const _components = EquipmentDetailSectionId.components;

/// The shared default with [hidden] switched off.
List<EquipmentDetailSectionConfig> _shared([
  Set<EquipmentDetailSectionId> hidden = const {},
]) => [
  for (final s in EquipmentDetailSectionConfig.defaultSections)
    s.copyWith(visible: !hidden.contains(s.id)),
];

bool _shows(
  EquipmentTypeSections byType,
  List<EquipmentDetailSectionConfig> shared,
  EquipmentType type,
  EquipmentDetailSectionId id,
) => byType.applyTo(shared, type).firstWhere((s) => s.id == id).visible;

void main() {
  final hidden = EquipmentTypeSections.none.withVisibility(
    _mask,
    _clocks,
    visible: false,
    shared: true,
  );

  test('a type without differences follows the shared choice', () {
    for (final on in [true, false]) {
      final shared = _shared(on ? {} : {_clocks});
      expect(_shows(EquipmentTypeSections.none, shared, _mask, _clocks), on);
    }
  });

  test('a section hidden for one type stays for the others', () {
    expect(_shows(hidden, _shared(), _mask, _clocks), isFalse);
    expect(_shows(hidden, _shared(), EquipmentType.regulator, _clocks), isTrue);
  });

  test('a section hidden for all can be shown for one type', () {
    final shared = _shared({_clocks});
    final shown = EquipmentTypeSections.none.withVisibility(
      _mask,
      _clocks,
      visible: true,
      shared: false,
    );
    expect(_shows(shown, shared, _mask, _clocks), isTrue);
    expect(_shows(shown, shared, EquipmentType.regulator, _clocks), isFalse);
  });

  test('the shared order is kept', () {
    final reversed = _shared().reversed.toList();
    expect([
      for (final s in hidden.applyTo(reversed, _mask)) s.id,
    ], EquipmentDetailSectionId.values.reversed);
  });

  test('switching back to the shared choice drops the difference', () {
    final back = hidden.withVisibility(
      _mask,
      _clocks,
      visible: true,
      shared: true,
    );
    expect(back, EquipmentTypeSections.none);
    expect(back.toJson(), isNull);
  });

  test('without clears one type only', () {
    final two = hidden.withVisibility(
      EquipmentType.snorkel,
      _components,
      visible: false,
      shared: true,
    );
    expect(two.without(_mask).sectionsOf(_mask), isEmpty);
    expect(two.without(_mask).sectionsOf(EquipmentType.snorkel), {
      _components: false,
    });
  });

  test('copied replaces the targets and leaves the source', () {
    final start = hidden.withVisibility(
      EquipmentType.snorkel,
      _components,
      visible: false,
      shared: true,
    );
    final copied = start.copied(
      source: _mask,
      targets: [EquipmentType.snorkel, EquipmentType.fins, _mask],
      applies: (_, _) => true,
    );
    expect(copied.sectionsOf(EquipmentType.snorkel), {_clocks: false});
    expect(copied.sectionsOf(EquipmentType.fins), {_clocks: false});
    expect(copied.sectionsOf(_mask), {_clocks: false});
  });

  test('copied leaves sections the two types do not share', () {
    const twinSet = EquipmentDetailSectionId.twinSet;
    final start = hidden.withVisibility(
      EquipmentType.tank,
      twinSet,
      visible: false,
      shared: true,
    );
    final copied = start.copied(
      source: _mask,
      targets: [EquipmentType.tank],
      applies: (id, type) => id != twinSet || type == EquipmentType.tank,
    );
    expect(copied.sectionsOf(EquipmentType.tank), {
      _clocks: false,
      twinSet: false,
    });
  });

  test('a target that can take over nothing is left as it is', () {
    const twinSet = EquipmentDetailSectionId.twinSet;
    final start = EquipmentTypeSections.fromJson(
      '{"tank":{"${twinSet.name}":false},"mask":{"serviceClocks":false}}',
    );
    bool applies(EquipmentDetailSectionId id, EquipmentType type) =>
        id != twinSet || type == EquipmentType.tank;
    expect(
      start.canCopy(
        source: EquipmentType.tank,
        target: _mask,
        applies: applies,
      ),
      isFalse,
    );
    expect(
      start.copied(
        source: EquipmentType.tank,
        targets: [_mask],
        applies: applies,
      ),
      start,
    );
  });

  test('a choice the shared one comes to match is no difference now', () {
    Map<EquipmentDetailSectionId, bool> differences(
      Set<EquipmentDetailSectionId> sharedHidden, {
      bool offered = true,
    }) => hidden.differencesOf(
      _mask,
      _shared(sharedHidden),
      offered: (_, _) => offered,
    );
    expect(differences({}), {_clocks: false});
    expect(differences({_clocks}), isEmpty);
    expect(differences({}, offered: false), isEmpty);
  });

  group('stored form', () {
    test('round-trips', () {
      expect(hidden.toJson(), '{"mask":{"serviceClocks":false}}');
      expect(EquipmentTypeSections.fromJson(hidden.toJson()), hidden);
      expect(
        EquipmentTypeSections.fromJson(hidden.toJson()).hashCode,
        hidden.hashCode,
      );
    });

    test('unreadable input reads as no differences', () {
      for (final json in [null, '', 'nope', '[]', '3', '{"mask":[]}', '{}']) {
        expect(
          EquipmentTypeSections.fromJson(json),
          EquipmentTypeSections.none,
          reason: '$json',
        );
      }
    });

    test('a value that is no yes or no is dropped', () {
      final read = EquipmentTypeSections.fromJson(
        '{"mask":{"serviceClocks":"no","components":false}}',
      );
      expect(read.sectionsOf(_mask), {_components: false});
    });

    test('names a newer release wrote survive a change here', () {
      final read = EquipmentTypeSections.fromJson(
        '{"jetpack":{"details":false},"mask":{"hologram":false}}',
      );
      expect(read.sectionsOf(_mask), isEmpty);
      final changed = read.withVisibility(
        _mask,
        _clocks,
        visible: false,
        shared: true,
      );
      expect(jsonDecode(changed.toJson()!), {
        'jetpack': {'details': false},
        'mask': {'hologram': false, 'serviceClocks': false},
      });
    });
  });
}
