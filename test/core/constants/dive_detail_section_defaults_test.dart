import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/dive_detail_section_defaults.dart';
import 'package:submersion/core/constants/dive_detail_sections.dart';

typedef _Id = DiveDetailSectionId;

/// The four defaults that shipped before v1.8.9, as the spec lists them
/// (docs/design/specs/2026-12-19-dive-detail-default-card-order-design.md).
const _shipped0 = [
  _Id.profile, _Id.decoStatus, _Id.tissueLoading, _Id.safetyReview, //
  _Id.sacSegments, _Id.details, _Id.environment, _Id.altitude, _Id.health,
  _Id.surfaceGps, _Id.tide, _Id.navTrack, _Id.weights, _Id.tanks,
  _Id.buddies, _Id.signatures, _Id.equipment, _Id.sightings, _Id.media,
  _Id.tags, _Id.notes, _Id.incidents, _Id.documents, _Id.customFields,
  _Id.diveLab, _Id.dataSources,
];
const _shipped1 = [
  _Id.profile, _Id.decoStatus, _Id.tissueLoading, _Id.safetyReview, //
  _Id.sacSegments, _Id.details, _Id.environment, _Id.altitude, _Id.health,
  _Id.tide, _Id.navTrack, _Id.surfaceGps, _Id.weights, _Id.tanks,
  _Id.buddies, _Id.signatures, _Id.equipment, _Id.sightings, _Id.media,
  _Id.tags, _Id.notes, _Id.incidents, _Id.documents, _Id.customFields,
  _Id.diveLab, _Id.dataSources,
];
const _shipped2 = [
  _Id.profile, _Id.decoStatus, _Id.tissueLoading, _Id.safetyReview, //
  _Id.sacSegments, _Id.details, _Id.environment, _Id.altitude, _Id.health,
  _Id.surfaceGps, _Id.tide, _Id.navTrack, _Id.tanks, _Id.weights,
  _Id.buddies, _Id.signatures, _Id.equipment, _Id.sightings, _Id.media,
  _Id.tags, _Id.notes, _Id.incidents, _Id.documents, _Id.customFields,
  _Id.diveLab, _Id.dataSources,
];
const _shipped3 = [
  _Id.profile, _Id.decoStatus, _Id.tissueLoading, _Id.safetyReview, //
  _Id.tanks, _Id.sacSegments, _Id.details, _Id.environment, _Id.altitude,
  _Id.health, _Id.surfaceGps, _Id.tide, _Id.navTrack, _Id.weights,
  _Id.buddies, _Id.signatures, _Id.equipment, _Id.sightings, _Id.media,
  _Id.tags, _Id.notes, _Id.incidents, _Id.documents, _Id.customFields,
  _Id.diveLab, _Id.dataSources,
];

const _newDefault = [
  _Id.profile, _Id.decoStatus, _Id.tissueLoading, _Id.safetyReview, //
  _Id.tanks, _Id.sacSegments, _Id.media, _Id.details, _Id.environment,
  _Id.altitude, _Id.health, _Id.surfaceGps, _Id.tide, _Id.navTrack,
  _Id.weights, _Id.equipment, _Id.buddies, _Id.signatures, _Id.sightings,
  _Id.tags, _Id.notes, _Id.incidents, _Id.documents, _Id.customFields,
  _Id.diveLab, _Id.dataSources,
];

/// A saved list holding [ids] in that order, read the way the app reads one.
List<DiveDetailSectionConfig> _read(List<String> ids) =>
    DiveDetailSectionConfig.sectionsFromJson(
      jsonEncode([
        for (final id in ids) {'id': id, 'visible': true},
      ]),
    );

List<DiveDetailSectionConfig> _configs(List<_Id> ids) => [
  for (final id in ids)
    DiveDetailSectionConfig(id: id, visible: id.visibleByDefault),
];

List<_Id> _ids(List<DiveDetailSectionConfig> sections) => [
  for (final s in sections) s.id,
];

List<_Id> _swapped(List<_Id> ids, _Id a, _Id b) {
  final out = List.of(ids);
  final i = out.indexOf(a), j = out.indexOf(b);
  out[i] = b;
  out[j] = a;
  return out;
}

void main() {
  test('defaultSections follows the new order', () {
    final ids = _ids(DiveDetailSectionConfig.defaultSections);
    expect(ids, _newDefault);
    expect(ids.indexOf(_Id.media), ids.indexOf(_Id.details) - 1);
    expect(ids.indexOf(_Id.equipment), ids.indexOf(_Id.weights) + 1);
    expect(_Id.values, _newDefault);
  });

  test('every shipped order names each current id once', () {
    for (final order in kShippedDiveDetailOrders) {
      expect(order, hasLength(_Id.values.length));
      expect(order.toSet(), _Id.values.toSet());
    }
  });

  test('the shipped orders are the four old defaults and the current one', () {
    expect(kShippedDiveDetailOrders, [
      _shipped0,
      _shipped1,
      _shipped2,
      _shipped3,
      _Id.values,
    ]);
  });

  test('each historical default reads untouched', () {
    for (final order in [_shipped0, _shipped1, _shipped2, _shipped3]) {
      final resolved = resolveDiveDetailOrder(
        _read([for (final id in order) id.name]),
        flag: false,
      );
      expect(resolved.customised, isFalse, reason: '$order');
      expect(_ids(resolved.sections), _Id.values);
    }
  });

  test('raw v1.4.0 list reads untouched', () {
    final resolved = resolveDiveDetailOrder(
      _read(
        'decoO2 sacSegments details environment altitude tide weights tanks '
                'buddies signatures equipment sightings media tags notes '
                'customFields dataSources'
            .split(' '),
      ),
      flag: false,
    );
    expect(resolved.customised, isFalse);
    expect(_ids(resolved.sections), _Id.values);
  });

  test('raw list with retired and unknown ids reads untouched', () {
    final resolved = resolveDiveDetailOrder(
      _read(
        'decoO2 safetyReview sacSegments details environment altitude tide '
                'reefHealth surfaceGps weights buoyancy tanks buddies '
                'signatures equipment sightings media tags notes customFields '
                'preDiveChecklist dataSources'
            .split(' '),
      ),
      flag: false,
    );
    expect(resolved.customised, isFalse);
    expect(_ids(resolved.sections), _Id.values);
  });

  test('resolution keeps visibility and fold', () {
    final saved = [
      for (final s in _configs(_shipped3))
        switch (s.id) {
          _Id.media => s.copyWith(visible: false),
          _Id.notes => s.copyWith(expanded: true),
          _ => s,
        },
    ];
    final resolved = resolveDiveDetailOrder(saved, flag: false);
    expect(_ids(resolved.sections), _Id.values);
    final byId = {for (final s in resolved.sections) s.id: s};
    expect(byId[_Id.media]!.visible, isFalse);
    expect(byId[_Id.notes]!.expanded, isTrue);
    expect(byId[_Id.incidents]!.visible, isFalse);
    expect(byId[_Id.details]!.visible, isTrue);
  });

  test('custom order stays', () {
    final saved = _configs(_swapped(_shipped3, _Id.tags, _Id.notes));
    final resolved = resolveDiveDetailOrder(saved, flag: false);
    expect(resolved.customised, isTrue);
    expect(resolved.sections, same(saved));
  });

  test('flag wins over a shipped order', () {
    final saved = _configs(_shipped3);
    final resolved = resolveDiveDetailOrder(saved, flag: true);
    expect(resolved.customised, isTrue);
    expect(_ids(resolved.sections), _shipped3);
  });

  test('an id the shipped order lacks does not break the match', () {
    final withoutLab = [
      for (final id in _shipped3)
        if (id != _Id.diveLab) id,
    ];
    final labOnTop = [_Id.diveLab, ...withoutLab];
    expect(
      isShippedDiveDetailOrder(_configs(_shipped3), orders: [withoutLab]),
      isTrue,
    );
    expect(
      isShippedDiveDetailOrder(_configs(labOnTop), orders: [withoutLab]),
      isTrue,
    );
    expect(
      isShippedDiveDetailOrder(
        _configs(_swapped(_shipped3, _Id.tags, _Id.notes)),
        orders: [withoutLab],
      ),
      isFalse,
    );
  });
}
