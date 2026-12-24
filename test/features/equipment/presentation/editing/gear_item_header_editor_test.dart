import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:package_info_plus/package_info_plus.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_tag_repository.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_edit_fields.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_header_editor.dart';
import 'package:submersion/features/equipment/presentation/helpers/equipment_web_link_launcher.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_type_picker.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';
import 'package:submersion/features/tags/presentation/widgets/scoped_tags_field.dart';
import 'package:submersion/features/tags/presentation/widgets/tag_chip.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/shared/widgets/record_editing/sitting_load_failed.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

/// A count to bump, so the active gear, which watches it, reloads as it
/// does when the active diver changes.
class _Tick extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

final _reloadTick = NotifierProvider<_Tick, int>(_Tick.new);

/// The gear item's header block edited in place (issue #4527, phase 3,
/// plan 6): its name, type, tags and the purchase of wishlist gear.
void main() {
  const apex = EquipmentItem(
    id: 'g1',
    name: 'Apex',
    type: EquipmentType.regulator,
  );

  setUp(() async {
    await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    await EquipmentRepository().createEquipment(apex);
    await DatabaseService.instance.database.customStatement(
      'INSERT INTO tags (id, name, created_at, updated_at, '
      'applies_to_dives, applies_to_sites, applies_to_equipment) VALUES '
      "('t1', 'Travel kit', 0, 0, 0, 0, 1), "
      "('t2', 'Spare', 0, 0, 0, 0, 1)",
    );
    await EquipmentTagRepository().replaceTags('g1', ['t1']);
  });
  tearDown(tearDownTestDatabase);

  Future<EditSession<EquipmentItem>> pumpEditor(
    WidgetTester tester, {
    EquipmentItem item = apex,
    Future<bool> Function()? hasDevice,
    Locale locale = const Locale('en'),
    List<EquipmentItem> active = const [],
    Future<List<EquipmentItem>> Function(Ref ref)? readActive,
    List<dynamic> extra = const [],
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(800, 1600);
    addTearDown(tester.view.reset);
    final session = EditSession(item);
    addTearDown(session.dispose);
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          equipmentHasDeviceProvider(
            item.id,
          ).overrideWith((ref) => hasDevice?.call() ?? Future.value(false)),
          activeEquipmentProvider.overrideWith(
            (ref) => readActive?.call(ref) ?? Future.value(active),
          ),
          ...extra,
        ].cast(),
        child: MaterialApp(
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: GearItemHeaderEditor(session: session)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return session;
  }

  EquipmentTypeField typeDropdown(WidgetTester tester) =>
      tester.widget<EquipmentTypeField>(find.byType(EquipmentTypeField));

  testWidgets('a tag read that failed says so and offers to read again', (
    tester,
  ) async {
    await DatabaseService.instance.database.customStatement(
      'DROP TABLE equipment_tags',
    );
    final session = await pumpEditor(tester);

    expect(gearItemTagsList.failed(session), isTrue);
    expect(find.byType(SittingLoadFailed), findsOneWidget);
    // Nothing can be typed over tags it never read, and none are written.
    expect(
      tester.widget<ScopedTagsField>(find.byType(ScopedTagsField)).enabled,
      isFalse,
    );
    expect(session.isHeld(gearItemTagsList.key), isFalse);
  });

  testWidgets('a type its host cannot hold drops the host', (tester) async {
    const computer = EquipmentItem(
      id: 'dc1',
      name: 'Perdix',
      type: EquipmentType.computer,
    );
    final session = await pumpEditor(
      tester,
      item: const EquipmentItem(
        id: 'g1',
        name: 'Cell',
        type: EquipmentType.battery,
        parentEquipmentId: 'dc1',
      ),
      active: const [computer],
    );

    typeDropdown(tester).onChanged!(EquipmentType.o2Cell);
    await tester.pumpAndSettle();

    expect(session.working.type, EquipmentType.o2Cell);
    expect(session.working.parentEquipmentId, isNull);
  });

  // Until the active gear is read the host cannot be checked, so a fitted
  // item's type waits: a quick change must not keep a host the new type
  // cannot be fitted to, which the save would write.
  testWidgets("a fitted item's type waits for the active gear", (tester) async {
    final active = Completer<List<EquipmentItem>>();
    const cell = EquipmentItem(
      id: 'g1',
      name: 'Cell',
      type: EquipmentType.battery,
      parentEquipmentId: 'dc1',
    );
    await pumpEditor(tester, item: cell, readActive: (_) => active.future);

    expect(typeDropdown(tester).onChanged, isNull);

    active.complete(const [
      EquipmentItem(id: 'dc1', name: 'Perdix', type: EquipmentType.computer),
    ]);
    await tester.pumpAndSettle();
    expect(typeDropdown(tester).onChanged, isNotNull);
  });

  // A reload the active gear's own dependencies start (the active diver
  // changing) keeps the old list, but a type picked then could not check
  // the host against it, so the type waits again until the reload answers.
  testWidgets("a fitted item's type waits while the active gear reloads", (
    tester,
  ) async {
    final reloaded = Completer<List<EquipmentItem>>();
    var reads = 0;
    await pumpEditor(
      tester,
      item: const EquipmentItem(
        id: 'g1',
        name: 'Cell',
        type: EquipmentType.battery,
        parentEquipmentId: 'dc1',
      ),
      readActive: (ref) {
        ref.watch(_reloadTick);
        return reads++ == 0
            ? Future.value(const [
                EquipmentItem(
                  id: 'dc1',
                  name: 'Perdix',
                  type: EquipmentType.computer,
                ),
              ])
            : reloaded.future;
      },
    );
    expect(typeDropdown(tester).onChanged, isNotNull);

    ProviderScope.containerOf(
      tester.element(find.byType(GearItemHeaderEditor)),
    ).read(_reloadTick.notifier).bump();
    await tester.pump();

    expect(typeDropdown(tester).onChanged, isNull);
  });

  testWidgets('an item with no host picks its type while the active gear '
      'loads', (tester) async {
    await pumpEditor(
      tester,
      readActive: (_) => Completer<List<EquipmentItem>>().future,
    );

    expect(typeDropdown(tester).onChanged, isNotNull);
  });

  testWidgets("a tag chip's remove holds the tags without it", (tester) async {
    final session = await pumpEditor(tester);

    await tester.tap(
      find.descendant(
        of: find.widgetWithText(TagChip, 'Travel kit'),
        matching: find.byIcon(Icons.close),
      ),
    );
    await tester.pumpAndSettle();

    expect(session.isHeld(gearItemTagsList.key), isTrue);
    expect(gearItemTagsList.current(session), isEmpty);
    expect(session.changedCardIds, {'header'});
  });

  testWidgets('the type is locked for an item a computer names', (
    tester,
  ) async {
    await pumpEditor(tester, hasDevice: () async => true);

    expect(typeDropdown(tester).onChanged, isNull);
  });

  testWidgets('an item with no device can change type', (tester) async {
    final session = await pumpEditor(tester);

    expect(typeDropdown(tester).onChanged, isNotNull);
    typeDropdown(tester).onChanged!(EquipmentType.bcd);
    await tester.pumpAndSettle();

    expect(session.working.type, EquipmentType.bcd);
    expect(session.changedCardIds, contains('header'));
  });

  testWidgets('the type stays locked while the device lookup loads', (
    tester,
  ) async {
    await pumpEditor(
      tester,
      hasDevice: () => Future<bool>.delayed(const Duration(days: 1)),
    );

    expect(typeDropdown(tester).onChanged, isNull);
  });

  testWidgets('the type opens the grouped picker and picks there (#5248)', (
    tester,
  ) async {
    final session = await pumpEditor(tester);
    await tester.tap(find.byKey(const ValueKey('gear-edit-type')));
    await tester.pumpAndSettle();
    expect(find.text('Life support'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('equipment-type-picker-search')),
      'scooter',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('equipment-type-picker-dpv')));
    await tester.pumpAndSettle();
    expect(session.valueOf(gearTypeField), EquipmentType.dpv);
  });

  testWidgets('a search that finds no type offers Suggest a category', (
    tester,
  ) async {
    await pumpEditor(tester);
    await tester.tap(find.byKey(const ValueKey('gear-edit-type')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('equipment-type-picker-search')),
      'xyzzy',
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('equipment-type-picker-suggest')),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('equipment-suggest-open')),
      findsOneWidget,
    );
  });

  testWidgets('the header editor shows the stored tags', (tester) async {
    await pumpEditor(tester);

    expect(find.text('Travel kit'), findsOneWidget);
  });

  testWidgets('tag suggestions are equipment tags only', (tester) async {
    await pumpEditor(tester);

    expect(
      tester.widget<ScopedTagsField>(find.byType(ScopedTagsField)).scope,
      TagScope.equipment,
    );
  });

  testWidgets('the tags field is inert until the sitting\'s list has loaded', (
    tester,
  ) async {
    final session = EditSession(apex);
    addTearDown(session.dispose);
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          equipmentHasDeviceProvider('g1').overrideWith((ref) async => false),
          activeEquipmentProvider.overrideWith((ref) async => const []),
        ].cast(),
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: GearItemHeaderEditor(session: session)),
        ),
      ),
    );

    // The first frame, before the read has answered.
    expect(
      tester.widget<ScopedTagsField>(find.byType(ScopedTagsField)).enabled,
      isFalse,
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<ScopedTagsField>(find.byType(ScopedTagsField)).enabled,
      isTrue,
    );
  });

  testWidgets('Mark purchased sets Active and today\'s date, keeping a set '
      'date', (tester) async {
    final wanted = apex.copyWith(
      status: EquipmentStatus.wanted,
      isActive: false,
    );
    final session = await pumpEditor(tester, item: wanted);

    await tester.tap(find.byKey(const ValueKey('gear-edit-mark-purchased')));
    await tester.pumpAndSettle();

    final now = DateTime.now();
    expect(session.working.status, EquipmentStatus.active);
    expect(session.working.isActive, isTrue);
    expect(
      session.working.purchaseDate,
      DateTime(now.year, now.month, now.day),
    );
    expect(session.changedCardIds, {'details'});
    expect(
      find.byKey(const ValueKey('gear-edit-mark-purchased')),
      findsNothing,
    );
  });

  testWidgets('Mark purchased keeps a purchase date already set', (
    tester,
  ) async {
    final wanted = apex.copyWith(
      status: EquipmentStatus.wanted,
      isActive: false,
      purchaseDate: DateTime(2025, 2, 3),
    );
    final session = await pumpEditor(tester, item: wanted);

    await tester.tap(find.byKey(const ValueKey('gear-edit-mark-purchased')));
    await tester.pumpAndSettle();

    expect(session.working.purchaseDate, DateTime(2025, 2, 3));
  });

  group('Add to my gear (#3326)', () {
    const button = ValueKey('gear-edit-add-to-my-gear');
    final rental = apex.copyWith(
      status: EquipmentStatus.notOwned,
      isActive: false,
      attributes: [
        EquipmentAttribute.curated(
          equipmentId: 'g1',
          key: EquipmentAttrKeys.borrowedFrom,
          valueText: 'Reef Divers',
        ),
      ],
    );

    testWidgets('makes it Active and dated today, keeping its From', (
      tester,
    ) async {
      final session = await pumpEditor(tester, item: rental);
      expect(find.text('Add to my gear'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('gear-edit-mark-purchased')),
        findsNothing,
      );

      await tester.tap(find.byKey(button));
      await tester.pumpAndSettle();

      final now = DateTime.now();
      final item = session.working;
      expect((item.status, item.isActive), (EquipmentStatus.active, true));
      expect(item.purchaseDate, DateTime(now.year, now.month, now.day));
      expect(item.borrowedFrom, 'Reef Divers');
      expect(find.byKey(button), findsNothing);
    });

    testWidgets('keeps a purchase date already set', (tester) async {
      final bought = DateTime(2025, 2, 3);
      final session = await pumpEditor(
        tester,
        item: rental.copyWith(purchaseDate: bought),
      );

      await tester.tap(find.byKey(button));
      await tester.pumpAndSettle();

      expect(session.working.purchaseDate, bought);
    });

    testWidgets('is offered for no other status', (tester) async {
      for (final status in EquipmentStatus.values) {
        if (status == EquipmentStatus.notOwned) continue;
        await tester.pumpWidget(const SizedBox.shrink());
        await pumpEditor(tester, item: apex.copyWith(status: status));
        expect(find.byKey(button), findsNothing, reason: status.name);
      }
    });
  });

  group('Suggest a category (issue #5103)', () {
    const suggestLink = ValueKey('gear-edit-suggest-category');

    /// Overrides that record each launched URL and answer [opens].
    List<dynamic> launchOverrides(
      List<Uri> launched, {
      bool opens = true,
      bool versionFails = false,
    }) => [
      equipmentWebLinkLaunchProvider.overrideWithValue((uri) async {
        launched.add(uri);
        return opens;
      }),
      packageInfoProvider.overrideWith(
        (ref) async => versionFails
            ? throw StateError('no version.json')
            : PackageInfo(
                appName: 'Submersion',
                packageName: 'app.submersion',
                version: '1.8.7',
                buildNumber: '8001',
              ),
      ),
      // The stored setting, not the language on screen.
      localeProvider.overrideWithValue('system'),
    ];

    Future<void> suggest(WidgetTester tester) async {
      await tester.tap(find.byKey(suggestLink));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('equipment-suggest-name')),
        'Octopus holder',
      );
      await tester.enterText(
        find.byKey(const ValueKey('equipment-suggest-reason')),
        'Not a hose and not a second stage.',
      );
      await tester.pump();
    }

    testWidgets('shows the suggest link under the type field', (tester) async {
      await pumpEditor(tester);

      expect(find.text("Can't find a fit? Suggest a category"), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(suggestLink)).dy,
        greaterThanOrEqualTo(
          tester.getBottomLeft(find.byKey(const ValueKey('gear-edit-type'))).dy,
        ),
      );
    });

    testWidgets('shows the link while the type is locked', (tester) async {
      await pumpEditor(tester, hasDevice: () async => true);

      expect(typeDropdown(tester).onChanged, isNull);
      expect(find.byKey(suggestLink), findsOneWidget);
    });

    testWidgets('the link opens the dialog and launches the form URL', (
      tester,
    ) async {
      final launched = <Uri>[];
      await pumpEditor(tester, extra: launchOverrides(launched));

      await suggest(tester);
      await tester.tap(find.byKey(const ValueKey('equipment-suggest-open')));
      await tester.pumpAndSettle();

      expect(launched, hasLength(1));
      final query = launched.single.queryParameters;
      expect(query['template'], 'equipment-suggestion.yml');
      expect(query['name'], 'Octopus holder');
      expect(query['kind'], 'Subcategory');
      expect(query['parent'], 'Regulator (regulator)');
      expect(query['app_version'], '1.8.7.8001');
      expect(query['locale'], 'en');
      expect(query.containsKey('example'), isFalse);
    });

    testWidgets('an unreadable app version still opens the issue', (
      tester,
    ) async {
      final launched = <Uri>[];
      await pumpEditor(
        tester,
        extra: launchOverrides(launched, versionFails: true),
      );

      await suggest(tester);
      await tester.tap(find.byKey(const ValueKey('equipment-suggest-open')));
      await tester.pumpAndSettle();

      expect(launched, hasLength(1));
      expect(launched.single.queryParameters['app_version'], 'unknown');
      expect(launched.single.queryParameters['name'], 'Octopus holder');
    });

    testWidgets('offers the working brand and model as the example', (
      tester,
    ) async {
      final launched = <Uri>[];
      final session = await pumpEditor(
        tester,
        item: apex.copyWith(brand: 'Apeks', model: 'XTX50'),
        extra: launchOverrides(launched),
      );
      session.set(gearTypeField, EquipmentType.secondStage);
      await tester.pumpAndSettle();

      await suggest(tester);
      expect(
        find.text('Include this item as an example (Apeks XTX50)'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('equipment-suggest-example')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('equipment-suggest-open')));
      await tester.pumpAndSettle();

      final query = launched.single.queryParameters;
      expect(query['example'], 'Apeks XTX50');
      expect(query['parent'], 'Second Stage (secondStage)');
    });

    testWidgets('a brand alone is the whole example', (tester) async {
      await pumpEditor(
        tester,
        item: apex.copyWith(brand: 'Apeks'),
        extra: launchOverrides(<Uri>[]),
      );

      await suggest(tester);

      expect(
        find.text('Include this item as an example (Apeks)'),
        findsOneWidget,
      );
    });

    testWidgets('Cancel launches nothing', (tester) async {
      final launched = <Uri>[];
      await pumpEditor(tester, extra: launchOverrides(launched));

      await suggest(tester);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(launched, isEmpty);
    });

    testWidgets('a failed launch offers Copy link', (tester) async {
      final launched = <Uri>[];
      await pumpEditor(tester, extra: launchOverrides(launched, opens: false));

      await suggest(tester);
      await tester.tap(find.byKey(const ValueKey('equipment-suggest-open')));
      await tester.pumpAndSettle();

      expect(launched, hasLength(1));
      expect(find.text('Could not open the link'), findsOneWidget);
      expect(find.text('Copy link'), findsOneWidget);
    });
  });

  testWidgets('a blank name shows its error', (tester) async {
    await pumpEditor(tester);

    await tester.enterText(find.byKey(const ValueKey('gear-edit-name')), '  ');
    await tester.pumpAndSettle();

    final l10n = lookupAppLocalizations(const Locale('en'));
    expect(find.text(l10n.equipment_edit_nameValidation), findsOneWidget);
  });

  group('the held tags', () {
    Future<List<String>> storedTagIds() async => [
      for (final t in await EquipmentTagRepository().getTagsForEquipment('g1'))
        t.id,
    ];

    Future<EditSession<EquipmentItem>> loaded() async {
      final session = EditSession(apex);
      addTearDown(session.dispose);
      await gearItemTagsList.load(session);
      return session;
    }

    test('a tag removed is written at Save', () async {
      final session = await loaded();
      gearItemTagsList.set(session, const []);

      expect(await storedTagIds(), ['t1']);
      await session.runHeldWrites();

      expect(await storedTagIds(), isEmpty);
    });

    test('untouched tags are not written', () async {
      final session = await loaded();
      session.set(gearNameField, 'Renamed');

      expect(session.isHeld(gearItemTagsList.key), isFalse);
    });

    test('a tag another device added meanwhile stays', () async {
      final session = await loaded();
      final travel = gearItemTagsList.current(session)!.single;
      gearItemTagsList.set(session, [travel, _tag('t2')]);
      gearItemTagsList.set(session, const []);
      await EquipmentTagRepository().replaceTags('g1', ['t1', 't2']);

      await session.runHeldWrites();

      expect(await storedTagIds(), ['t2']);
    });
  });
}

Tag _tag(String id) => Tag(
  id: id,
  name: id,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
);
