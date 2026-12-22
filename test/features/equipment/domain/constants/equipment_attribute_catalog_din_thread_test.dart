import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/catalogue/catalogue_attribute_keys.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_dependency.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/presentation/utils/equipment_attribute_l10n.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// The DIN thread of a regulator or first stage (issue #5808): offered right
/// after Connection, and kept only while Connection is DIN.
void main() {
  EquipmentAttribute curated(String key, String value) =>
      EquipmentAttribute.curated(equipmentId: 'e', key: key, valueText: value);

  List<String> keysOf(List<EquipmentAttribute> attrs) => [
    for (final a in attrs) '${a.isCustom ? 'custom:' : ''}${a.key}',
  ];

  test('regulator and first stage offer din_thread right after connection', () {
    for (final type in [EquipmentType.regulator, EquipmentType.firstStage]) {
      final keys = [
        for (final d in EquipmentAttributeCatalog.attributesFor(type)) d.key,
      ];
      expect(
        keys.indexOf(EquipmentAttrKeys.dinThread),
        keys.indexOf(EquipmentAttrKeys.connection) + 1,
        reason: type.name,
      );
    }
    final def = EquipmentAttributeCatalog.defFor('din_thread')!;
    expect(def.kind, AttributeKind.choice);
    expect(def.choiceKeys, ['g58_200', 'g58_300', 'm26x2']);
    expect(def.shownWhen!.key, 'connection');
    expect(def.shownWhen!.value, 'din');
  });

  test('din_thread is an offerable catalogue key', () {
    expect(exportEquipmentAttributeKeys()['firstStage']!['din_thread'], {
      'kind': 'choice',
      'choices': ['g58_200', 'g58_300', 'm26x2'],
    });
  });

  test('dropUnmetDependents keeps the thread under DIN', () {
    final attrs = [
      curated('connection', 'din'),
      curated('din_thread', 'm26x2'),
    ];
    expect(keysOf(dropUnmetDependents(attrs)), ['connection', 'din_thread']);
  });

  test('dropUnmetDependents drops the thread under Yoke', () {
    final attrs = [
      curated('connection', 'yoke'),
      curated('din_thread', 'm26x2'),
      EquipmentAttribute.curated(
        equipmentId: 'e',
        key: 'lp_ports',
        valueNum: 4,
      ),
    ];
    expect(keysOf(dropUnmetDependents(attrs)), ['connection', 'lp_ports']);
  });

  test('dropUnmetDependents drops the thread with no connection', () {
    expect(dropUnmetDependents([curated('din_thread', 'g58_300')]), isEmpty);
  });

  test('dropUnmetDependents keeps a custom din_thread field', () {
    final attrs = [
      curated('connection', 'yoke'),
      const EquipmentAttribute(
        id: 'c1',
        equipmentId: 'e',
        key: 'din_thread',
        isCustom: true,
        valueText: 'mine',
      ),
    ];
    expect(keysOf(dropUnmetDependents(attrs)), [
      'connection',
      'custom:din_thread',
    ]);
  });

  test('attributeDependencyMet reads the parent through the callback', () {
    final def = EquipmentAttributeCatalog.defFor('din_thread')!;
    expect(
      attributeDependencyMet(def, (k) => k == 'connection' ? 'din' : null),
      isTrue,
    );
    expect(attributeDependencyMet(def, (k) => 'yoke'), isFalse);
    expect(attributeDependencyMet(def, (k) => null), isFalse);
    final connection = EquipmentAttributeCatalog.defFor('connection')!;
    expect(attributeDependencyMet(connection, (k) => null), isTrue);
  });

  test('din_thread has English labels', () {
    final l10n = lookupAppLocalizations(const Locale('en'));
    expect(attributeLabel(l10n, 'din_thread'), 'DIN thread');
    expect(
      [
        for (final option in ['g58_200', 'g58_300', 'm26x2'])
          attributeChoiceLabel(l10n, 'din_thread', option),
      ],
      ['G 5/8", 200 bar', 'G 5/8", 300 bar', 'M26×2 (nitrox/O2)'],
    );
  });

  test('din_thread is labelled in every locale', () {
    for (final locale in AppLocalizations.supportedLocales) {
      final l10n = lookupAppLocalizations(locale);
      expect(attributeLabel(l10n, 'din_thread'), isNot('din_thread'));
      expect(
        attributeChoiceLabel(l10n, 'din_thread', 'm26x2'),
        contains('M26'),
        reason: locale.toLanguageTag(),
      );
    }
  });
}
