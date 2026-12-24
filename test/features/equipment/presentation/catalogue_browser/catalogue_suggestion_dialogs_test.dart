import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_component_repository.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_component.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/helpers/catalogue_suggestion_actions.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_component_providers.dart';

import '../../../../helpers/first_stage_fixtures.dart';
import 'catalogue_browser_test_kit.dart';

/// Answers with fixed parts, or fails when it has none.
class _Parts extends EquipmentComponentRepository {
  _Parts(this.parts);

  final List<EquipmentComponent>? parts;

  @override
  Future<List<EquipmentComponent>> getComponents(String parentId) async =>
      parts ?? (throw StateError('unreadable'));
}

void main() {
  final light = catalogueLight(
    'bigblue-al1200np',
    'Bigblue',
    'AL1200NP',
    attributes: {'lumens': 1200},
  );
  final catalogue = catalogueOf([light]);

  group('Suggest a correction', () {
    Future<CatalogueHarness> open(WidgetTester tester) async {
      final harness = await pumpCatalogueRoute(
        tester,
        catalogue: catalogue,
        location: '/equipment/catalogue/bigblue-al1200np',
      );
      await tester.scrollUntilVisible(find.text('Suggest a correction'), 300);
      await tester.tap(find.text('Suggest a correction'));
      await tester.pumpAndSettle();
      return harness;
    }

    testWidgets('the unit hint names no unit system (final review)', (
      tester,
    ) async {
      await open(tester);
      expect(find.text('Include its unit'), findsOneWidget);
    });

    testWidgets('asks for no unit on a field that has none (code review)', (
      tester,
    ) async {
      await open(tester);
      tester
          .widget<DropdownButtonFormField<String>>(
            find.byKey(const ValueKey('correction-field')),
          )
          .onChanged!('model');
      await tester.pumpAndSettle();
      expect(find.text('Include its unit'), findsNothing);
    });

    testWidgets('posts the current value and the field in English, whatever '
        'the app language (code review)', (tester) async {
      final harness = await pumpCatalogueRoute(
        tester,
        catalogue: catalogue,
        location: '/equipment/catalogue/bigblue-al1200np',
        locale: const Locale('de'),
      );
      const suggest = ValueKey('catalogue-suggest-correction');
      await tester.scrollUntilVisible(find.byKey(suggest), 300);
      await tester.tap(find.byKey(suggest));
      await tester.pumpAndSettle();
      tester
          .widget<DropdownButtonFormField<String>>(
            find.byKey(const ValueKey('correction-field')),
          )
          .onChanged!('depth_rating_m');
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('correction-suggested')),
        '120',
      );
      await tester.pumpAndSettle();
      final preview = tester
          .widget<Text>(find.byKey(const ValueKey('suggest-preview-text')))
          .data!;
      expect(preview, contains('Depth rating'));
      expect(preview, contains('Not listed'));
      await tester.tap(find.byKey(const ValueKey('suggest-open')));
      await tester.pumpAndSettle();
      final query = harness.launched.single.queryParameters;
      expect(query['field'], 'Depth rating (depth_rating_m)');
      expect(query['current'], 'Not listed');
    });

    testWidgets('keeps a unit typed in another case once (code review)', (
      tester,
    ) async {
      const tank = EquipmentCatalogueRecord(
        id: 'faber-12',
        manufacturer: 'Faber',
        model: 'FX 12',
        type: EquipmentType.tank,
        attributes: {'volume_l': 12},
      );
      final harness = await pumpCatalogueRoute(
        tester,
        catalogue: catalogueOf([tank]),
        location: '/equipment/catalogue/faber-12',
      );
      await tester.scrollUntilVisible(find.text('Suggest a correction'), 300);
      await tester.tap(find.text('Suggest a correction'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('correction-suggested')),
        '12.5l',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('suggest-open')));
      await tester.pumpAndSettle();
      expect(harness.launched.single.queryParameters['suggested'], '12.5l');
    });

    testWidgets('previews every field the issue posts (Copilot)', (
      tester,
    ) async {
      await open(tester);
      final preview = tester
          .widget<Text>(find.byKey(const ValueKey('suggest-preview-text')))
          .data!;
      expect(preview, contains('Bigblue AL1200NP (light)'));
      expect(preview, contains('record_id: bigblue-al1200np'));
      expect(preview, contains('catalogue_date: 2026-11-30'));
      expect(preview, contains('app_version: 1.8.8'));
      expect(preview, contains('locale: en'));
    });

    testWidgets('caps the note so the preview is what is posted', (
      tester,
    ) async {
      await open(tester);
      await tester.enterText(
        find.byKey(const ValueKey('suggest-note')),
        'n' * 900,
      );
      await tester.pumpAndSettle();
      final field = tester.widget<TextField>(
        find.byKey(const ValueKey('suggest-note')),
      );
      expect(field.controller!.text.length, 400);
    });

    testWidgets('a figure takes the diver unit as a suffix, and keeps it '
        '(Copilot)', (tester) async {
      final harness = await open(tester);
      await tester.tap(find.byKey(const ValueKey('correction-field')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Depth rating').last);
      await tester.pumpAndSettle();
      expect(find.text('m'), findsWidgets);
      await tester.enterText(
        find.byKey(const ValueKey('correction-suggested')),
        '120',
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Suggested value: 120 m'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('suggest-open')));
      await tester.pumpAndSettle();
      expect(harness.launched.single.queryParameters['suggested'], '120 m');
    });

    testWidgets('the preview shows text shortened to fit the link (Copilot)', (
      tester,
    ) async {
      await open(tester);
      await tester.enterText(
        find.byKey(const ValueKey('correction-suggested')),
        '漢' * 200,
      );
      await tester.enterText(
        find.byKey(const ValueKey('suggest-source')),
        '漢' * 300,
      );
      await tester.enterText(
        find.byKey(const ValueKey('suggest-note')),
        '漢' * 400,
      );
      await tester.pumpAndSettle();
      final preview = tester.widget<Text>(
        find.byKey(const ValueKey('suggest-preview-text')),
      );
      expect(preview.data, isNot(contains('漢' * 400)));
    });

    testWidgets('Cancel posts nothing', (tester) async {
      final harness = await open(tester);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(harness.launched, isEmpty);
      expect(find.byKey(const ValueKey('correction-field')), findsNothing);
    });

    testWidgets('refuses an empty suggested value', (tester) async {
      final harness = await open(tester);
      await tester.tap(find.byKey(const ValueKey('suggest-open')));
      await tester.pumpAndSettle();
      expect(find.text('Enter a suggested value'), findsOneWidget);
      expect(harness.launched, isEmpty);
    });

    testWidgets('opens the correction form for the chosen field', (
      tester,
    ) async {
      final harness = await open(tester);
      await tester.tap(find.byKey(const ValueKey('correction-field')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lumens').last);
      await tester.pumpAndSettle();
      expect(find.text('1200'), findsWidgets);
      await tester.enterText(
        find.byKey(const ValueKey('correction-suggested')),
        '1250',
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('posted publicly'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('suggest-open')));
      await tester.pumpAndSettle();
      final query = harness.launched.single.queryParameters;
      expect(
        harness.launched.single.path,
        '/submersion-app/equipment-catalogue/issues/new',
      );
      expect(query['field'], 'Lumens (lumens)');
      expect(query['current'], '1200');
      expect(query['suggested'], '1250');
      expect(query['record_id'], 'bigblue-al1200np');
      expect(query['app_version'], contains('1.8.8'));
    });
  });

  group('Suggest a model', () {
    testWidgets('from an empty search, with the words as the model', (
      tester,
    ) async {
      final harness = await pumpCatalogueRoute(
        tester,
        catalogue: catalogue,
        location: '/equipment/catalogue?type=light',
      );
      await tester.enterText(
        find.byKey(const ValueKey('catalogue-search')),
        'Hydra 3000',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Suggest a model'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('new-model-maker')),
        'Kraken Sports',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('suggest-open')));
      await tester.pumpAndSettle();
      final query = harness.launched.single.queryParameters;
      expect(query['template'], 'new-model.yml');
      expect(query['maker'], 'Kraken Sports');
      expect(query['model'], 'Hydra 3000');
      expect(query['type'], 'Light (light)');
    });

    testWidgets('previews the type as it is posted (code review)', (
      tester,
    ) async {
      await pumpCatalogueRoute(
        tester,
        catalogue: catalogue,
        location: '/equipment/catalogue?type=light&q=zzz',
        locale: const Locale('de'),
      );
      await tester.tap(find.byIcon(Icons.add_comment_outlined));
      await tester.pumpAndSettle();
      final preview = tester
          .widget<Text>(find.byKey(const ValueKey('suggest-preview-text')))
          .data!;
      expect(preview, contains('Light (light)'));
    });

    testWidgets('previews the app version and language it posts (Copilot)', (
      tester,
    ) async {
      await pumpCatalogueRoute(
        tester,
        catalogue: catalogue,
        location: '/equipment/catalogue?type=light&q=zzz',
      );
      await tester.tap(find.text('Suggest a model'));
      await tester.pumpAndSettle();
      final preview = tester
          .widget<Text>(find.byKey(const ValueKey('suggest-preview-text')))
          .data!;
      expect(preview, contains('app_version: 1.8.8'));
      expect(preview, contains('locale: en'));
    });

    testWidgets('asks for a maker and a model before opening', (tester) async {
      final harness = await pumpCatalogueRoute(
        tester,
        catalogue: catalogue,
        location: '/equipment/catalogue?type=light&q=zzz',
      );
      await tester.tap(find.text('Suggest a model'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('new-model-model')), '');
      await tester.tap(find.byKey(const ValueKey('suggest-open')));
      await tester.pumpAndSettle();
      expect(find.text('Enter the maker'), findsOneWidget);
      expect(find.text('Enter the model'), findsOneWidget);
      expect(harness.launched, isEmpty);
    });

    testWidgets("from an item, with only the model's specs, as ticked", (
      tester,
    ) async {
      const item = EquipmentItem(
        id: 'e1',
        name: 'Primary',
        type: EquipmentType.light,
        brand: 'Kraken Sports',
        model: 'Hydra 3000',
        attributes: [
          EquipmentAttribute(
            id: 'a1',
            equipmentId: 'e1',
            key: 'identifier',
            valueText: 'Light A',
          ),
          EquipmentAttribute(
            id: 'a2',
            equipmentId: 'e1',
            key: 'lumens',
            valueNum: 3000,
          ),
          EquipmentAttribute(
            id: 'a3',
            equipmentId: 'e1',
            key: 'depth_rating_m',
            valueNum: 100,
          ),
        ],
      );
      final harness = await pumpCatalogueWidget(
        tester,
        catalogue: catalogue,
        child: Consumer(
          builder: (context, ref, _) => Scaffold(
            body: TextButton(
              onPressed: () => suggestCatalogueModel(context, ref, item: item),
              child: const Text('go'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      expect(find.text('Lumens: 3000'), findsWidgets);
      expect(find.textContaining('Light A'), findsNothing);
      // Another type drops the specs, whose keys may not be that type's.
      void pickType(EquipmentType type) => tester
          .widget<DropdownButtonFormField<EquipmentType>>(
            find.byKey(const ValueKey('new-model-type')),
          )
          .onChanged!(type);
      pickType(EquipmentType.mask);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('new-model-spec-0')), findsNothing);
      pickType(EquipmentType.light);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('new-model-spec-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('suggest-open')));
      await tester.pumpAndSettle();
      final specs = harness.launched.single.queryParameters['specs'];
      expect(specs, 'Lumens: 3000');
    });

    group('from a regulator (issue #5807)', () {
      final dst = gearWith(
        'dst',
        EquipmentType.firstStage,
        attrs: {'connection': 'din', 'lp_ports': 4},
      );

      /// The specs the public issue would open with, for a regulator that
      /// stores 5 ports and a weight itself.
      Future<List<String>> specsWith(
        WidgetTester tester,
        List<EquipmentItem>? parts,
      ) async {
        final harness = await pumpCatalogueWidget(
          tester,
          catalogue: catalogue,
          extraOverrides: [
            equipmentComponentRepositoryProvider.overrideWithValue(
              _Parts(parts == null ? null : partsOf('set', parts)),
            ),
          ],
          child: Consumer(
            builder: (context, ref, _) => Scaffold(
              body: TextButton(
                onPressed: () => suggestCatalogueModel(
                  context,
                  ref,
                  item: gearWith(
                    'set',
                    EquipmentType.regulator,
                    brand: 'Apeks',
                    model: 'XTX999',
                    attrs: {'lp_ports': 5, 'dry_weight_kg': 1.0},
                  ),
                ),
                child: const Text('go'),
              ),
            ),
          ),
        );
        await tester.tap(find.text('go'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('suggest-open')));
        await tester.pumpAndSettle();
        final specs = harness.launched.single.queryParameters['specs'] ?? '';
        return specs.split('\n');
      }

      testWidgets("its first stage's values, not its own", (tester) async {
        final specs = await specsWith(tester, [dst]);

        expect(specs, contains('Connection: DIN'));
        expect(specs, contains('LP ports: 4'));
        expect(specs, isNot(contains('LP ports: 5')));
        expect(specs, contains(startsWith('Dry weight')));
      });

      testWidgets('none of them with several first stages, or with parts that '
          'cannot be read', (tester) async {
        for (final parts in [
          [dst, gearWith('mk25', EquipmentType.firstStage)],
          null,
        ]) {
          final specs = await specsWith(tester, parts);

          expect(specs, [startsWith('Dry weight')], reason: '$parts');
          await tester.pumpWidget(const SizedBox());
        }
      });

      testWidgets('its own without a first stage', (tester) async {
        final second = gearWith('xtx', EquipmentType.secondStage);

        expect(await specsWith(tester, [second]), contains('LP ports: 5'));
      });
    });
  });
}
