import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_set.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_set_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/equipment_dropdown_label.dart';
import 'package:submersion/features/pre_dive/data/repositories/pre_dive_session_repository.dart';
import 'package:submersion/features/pre_dive/data/repositories/pre_dive_template_repository.dart';
import 'package:submersion/features/pre_dive/domain/entities/pre_dive_checklist_template.dart';
import 'package:submersion/features/pre_dive/domain/entities/pre_dive_checklist_template_section.dart';
import 'package:submersion/features/pre_dive/domain/entities/pre_dive_session.dart';
import 'package:submersion/features/pre_dive/presentation/providers/pre_dive_providers.dart';
import 'package:submersion/features/pre_dive/presentation/widgets/start_session_sheet.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

/// Serves canned template items so selecting a template in the sheet can
/// reveal (or not) the equipment-set picker.
class _FakeTemplateRepo implements PreDiveTemplateRepository {
  final Map<String, List<PreDiveChecklistTemplateItem>> itemsByTemplate;
  final Map<String, String?> updatedEquipmentByItemId = {};

  _FakeTemplateRepo(this.itemsByTemplate);

  @override
  Future<List<PreDiveChecklistTemplateItem>> getItemsForTemplate(
    String templateId,
  ) async => itemsByTemplate[templateId] ?? const [];

  @override
  Future<List<PreDiveChecklistTemplateSection>> getSectionsForTemplate(
    String templateId,
  ) async => const [];

  @override
  Future<void> updateItemEquipment(String itemId, String? equipmentId) async {
    updatedEquipmentByItemId[itemId] = equipmentId;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Captures the composed start-session call so the begin flow can be asserted
/// without a database.
class _FakeSessionRepo implements PreDiveSessionRepository {
  int startCalls = 0;
  PreDiveChecklistTemplate? capturedTemplate;
  List<PreDiveSessionItem>? capturedItems;
  String? capturedDiverId;
  String? capturedDiveId;
  String? capturedEquipmentSetId;
  String? capturedEquipmentSetName;

  @override
  Future<PreDiveSession> startSession({
    required PreDiveChecklistTemplate template,
    required List<PreDiveSessionItem> items,
    List<PreDiveSessionSection> sections = const [],
    String? diverId,
    String? diveId,
    String? tripId,
    String? equipmentSetId,
    String? equipmentSetName,
  }) async {
    startCalls++;
    capturedTemplate = template;
    capturedItems = items;
    capturedDiverId = diverId;
    capturedDiveId = diveId;
    capturedEquipmentSetId = equipmentSetId;
    capturedEquipmentSetName = equipmentSetName;
    return PreDiveSession(
      id: 'newsession',
      templateName: template.name,
      startedAt: DateTime.fromMillisecondsSinceEpoch(0),
      createdAt: DateTime.fromMillisecondsSinceEpoch(0),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final now = DateTime.fromMillisecondsSinceEpoch(1700000000000);

  PreDiveChecklistTemplate template(
    String id,
    String name, {
    bool builtIn = false,
  }) => PreDiveChecklistTemplate(
    id: id,
    name: name,
    isBuiltIn: builtIn,
    createdAt: now,
    updatedAt: now,
  );

  PreDiveChecklistTemplateItem tItem(String templateId, PreDiveItemType type) =>
      PreDiveChecklistTemplateItem(
        id: '$templateId-i',
        templateId: templateId,
        title: 'T',
        itemType: type,
        createdAt: now,
        updatedAt: now,
      );

  final defaultSet = EquipmentSet(
    id: 'set1',
    name: 'Warm water rig',
    isDefault: true,
    equipmentIds: const ['g1'],
    createdAt: now,
    updatedAt: now,
  );

  final primaryComputer = EquipmentItem(
    id: 'g1',
    name: 'Primary computer',
    type: EquipmentType.values.first,
  );
  final backupComputer = EquipmentItem(
    id: 'g2',
    name: 'Backup computer',
    type: EquipmentType.values.first,
  );

  Future<void> pumpSheet(
    WidgetTester tester, {
    MockSettingsNotifier? settings,
    List<PreDiveChecklistTemplate>? templates,
    Locale locale = const Locale('en'),
    List<EquipmentItem>? gear,
  }) async {
    final fakeRepo = _FakeTemplateRepo({
      'plain': [tItem('plain', PreDiveItemType.check)],
      'packing': [tItem('packing', PreDiveItemType.equipmentSet)],
      'computer': [
        PreDiveChecklistTemplateItem(
          id: 'computer-i',
          templateId: 'computer',
          title: 'Computer check',
          itemType: PreDiveItemType.equipment,
          equipmentId: 'g1',
          createdAt: now,
          updatedAt: now,
        ),
      ],
    });
    await tester.pumpWidget(
      testApp(
        locale: locale,
        overrides: [
          settingsProvider.overrideWith(
            (ref) => settings ?? MockSettingsNotifier(),
          ),
          preDiveTemplateRepositoryProvider.overrideWithValue(fakeRepo),
          preDiveTemplatesProvider.overrideWith(
            (ref) async =>
                templates ??
                [
                  template('plain', 'BWRAF', builtIn: true),
                  template('packing', 'Gear Packing'),
                  template('computer', 'Computer Check'),
                ],
          ),
          equipmentSetsProvider.overrideWith((ref) async => [defaultSet]),
          allEquipmentProvider.overrideWith(
            (ref) async => gear ?? [primaryComputer, backupComputer],
          ),
        ],
        child: Builder(
          builder: (context) => Consumer(
            builder: (context, ref, _) => ElevatedButton(
              onPressed: () => showStartSessionSheet(context),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  Future<void> chooseComputerCheck(WidgetTester tester) async {
    await tester.tap(find.text('Checklist'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Computer Check').last);
    await tester.pumpAndSettle();
  }

  testWidgets('wishlist gear is not offered for an equipment item (#2025)', (
    tester,
  ) async {
    const wish = EquipmentItem(
      id: 'g3',
      name: 'Dream computer',
      type: EquipmentType.computer,
      status: EquipmentStatus.wanted,
      isActive: false,
    );
    await pumpSheet(tester, gear: [primaryComputer, backupComputer, wish]);
    await chooseComputerCheck(tester);

    await tester.tap(find.text('Primary computer'));
    await tester.pumpAndSettle();

    expect(find.text('Backup computer'), findsWidgets);
    expect(find.text('Dream computer'), findsNothing);
  });

  testWidgets('devices with the same name are told apart by their ID '
      '(#3191)', (tester) async {
    EquipmentItem perdix(String id, String identifier) => EquipmentItem(
      id: id,
      name: 'Perdix',
      type: EquipmentType.computer,
      attributes: [
        EquipmentAttribute.curated(
          equipmentId: id,
          key: EquipmentAttrKeys.identifier,
          valueText: identifier,
        ),
      ],
    );
    // The template remembers g1.
    await pumpSheet(tester, gear: [perdix('g1', 'Blue'), perdix('g2', 'Red')]);
    await chooseComputerCheck(tester);

    expect(find.textContaining('ID Blue', findRichText: true), findsOneWidget);
    expect(find.textContaining('ID Red', findRichText: true), findsNothing);

    await tester.tap(find.textContaining('ID Blue', findRichText: true));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('ID Red', findRichText: true).hitTestable(),
      findsOneWidget,
    );
  });

  testWidgets('a long device label ellipsizes rather than overflowing '
      '(#3191)', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final long = primaryComputer.copyWith(
      brand: 'Shearwater Research Incorporated',
      model: 'Perdix 2 Titanium Limited Edition',
      attributes: [
        EquipmentAttribute.curated(
          equipmentId: primaryComputer.id,
          key: EquipmentAttrKeys.identifier,
          valueText: 'Blue left wrist primary',
        ),
      ],
    );
    await pumpSheet(tester, gear: [long, backupComputer]);
    await chooseComputerCheck(tester);

    expect(tester.takeException(), isNull);
    expect(find.textContaining('ID Blue', findRichText: true), findsOneWidget);
    // Cut short on one line, not wrapped onto a second.
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.byType(EquipmentDropdownLabel),
        matching: find.byType(RichText),
      ),
    );
    expect(paragraph.didExceedMaxLines, isTrue);
    expect(
      paragraph.size.height,
      paragraph.getFullHeightForCaret(const TextPosition(offset: 0)),
    );
  });

  testWidgets('a remembered device now on the wishlist is not pre-filled '
      '(#2025)', (tester) async {
    // The template remembers g1, which the diver has since set to Wanted.
    final wishedPrimary = primaryComputer.copyWith(
      status: EquipmentStatus.wanted,
      isActive: false,
    );
    await pumpSheet(tester, gear: [wishedPrimary, backupComputer]);
    await chooseComputerCheck(tester);

    expect(tester.takeException(), isNull);
    expect(find.text('Primary computer'), findsNothing);
    expect(find.text('None'), findsOneWidget);
  });

  testWidgets(
    'equipment picker appears only for equipmentSet-bearing templates',
    (tester) async {
      await pumpSheet(tester);
      expect(find.text('Start pre-dive checklist'), findsOneWidget);
      expect(find.text('Equipment set'), findsNothing);

      // Choose the plain template: still no equipment picker.
      await tester.tap(find.text('Checklist'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('BWRAF').last);
      await tester.pumpAndSettle();
      expect(find.text('Equipment set'), findsNothing);

      // Choose the packing template: picker appears with the default set
      // pre-selected.
      await tester.tap(find.text('BWRAF'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gear Packing').last);
      await tester.pumpAndSettle();
      expect(find.text('Equipment set'), findsOneWidget);
      expect(find.text('Warm water rig'), findsOneWidget);
    },
  );

  testWidgets('Begin disabled until a template is chosen', (tester) async {
    await pumpSheet(tester);
    final begin = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Begin'),
    );
    expect(begin.onPressed, isNull);
  });

  /// Opens the sheet inside a GoRouter so the post-start `context.push` to the
  /// runner resolves. Returns the fake repos for assertions.
  Future<(_FakeSessionRepo, _FakeTemplateRepo)> pumpSheetForBegin(
    WidgetTester tester, {
    List<EquipmentItem>? gear,
    String? rememberedId,
  }) async {
    final fakeTemplateRepo = _FakeTemplateRepo({
      'plain': [tItem('plain', PreDiveItemType.check)],
      'packing': [tItem('packing', PreDiveItemType.equipmentSet)],
      'computer': [
        PreDiveChecklistTemplateItem(
          id: 'computer-i',
          templateId: 'computer',
          title: 'Computer check',
          itemType: PreDiveItemType.equipment,
          equipmentId: rememberedId,
          createdAt: now,
          updatedAt: now,
        ),
      ],
    });
    final fakeSessionRepo = _FakeSessionRepo();
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            body: Consumer(
              builder: (context, ref, _) => ElevatedButton(
                onPressed: () => showStartSessionSheet(context),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/pre-dive-sessions/:id',
          builder: (_, state) =>
              Scaffold(body: Text('SESSION ${state.pathParameters['id']}')),
        ),
      ],
    );
    await tester.pumpWidget(
      testAppRouter(
        router: router,
        overrides: [
          preDiveTemplateRepositoryProvider.overrideWithValue(fakeTemplateRepo),
          preDiveSessionRepositoryProvider.overrideWithValue(fakeSessionRepo),
          preDiveTemplatesProvider.overrideWith(
            (ref) async => [
              template('plain', 'BWRAF'),
              template('packing', 'Gear Packing'),
              template('computer', 'Computer Check'),
            ],
          ),
          equipmentSetsProvider.overrideWith((ref) async => [defaultSet]),
          allEquipmentProvider.overrideWith(
            (ref) async => gear ?? [primaryComputer, backupComputer],
          ),
          serviceClockStatusesProvider(
            'g1',
          ).overrideWith((ref) async => const []),
          serviceClockStatusesProvider(
            'g2',
          ).overrideWith((ref) async => const []),
          validatedCurrentDiverIdProvider.overrideWith((ref) async => 'diver1'),
        ],
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    return (fakeSessionRepo, fakeTemplateRepo);
  }

  testWidgets('Begin composes items and starts a session, then navigates', (
    tester,
  ) async {
    final (repo, _) = await pumpSheetForBegin(tester);

    // Choose the plain template (no equipment set involved).
    await tester.tap(find.text('Checklist'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('BWRAF').last);
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Begin'));
    await tester.pumpAndSettle();

    expect(repo.startCalls, 1);
    expect(repo.capturedTemplate?.id, 'plain');
    expect(repo.capturedDiverId, 'diver1');
    expect(repo.capturedItems, isNotEmpty);
    // Plain template carries no equipment set.
    expect(repo.capturedEquipmentSetId, isNull);
    expect(repo.capturedEquipmentSetName, isNull);
    // The runner route was pushed with the new session id.
    expect(find.text('SESSION newsession'), findsOneWidget);
  });

  testWidgets(
    'Begin on an equipmentSet template with no set chosen omits the set',
    (tester) async {
      final (repo, _) = await pumpSheetForBegin(tester);

      // Choose the packing template: the equipment picker appears with the
      // default set pre-selected.
      await tester.tap(find.text('Checklist'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gear Packing').last);
      await tester.pumpAndSettle();
      expect(find.text('Equipment set'), findsOneWidget);

      // Switch the equipment set to None so the gear-loading branch is
      // skipped (avoids hitting the concrete EquipmentRepository/database).
      await tester.tap(find.text('Warm water rig'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('None').last);
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilledButton, 'Begin'));
      await tester.pumpAndSettle();

      expect(repo.startCalls, 1);
      expect(repo.capturedTemplate?.id, 'packing');
      expect(repo.capturedEquipmentSetId, isNull);
      expect(repo.capturedEquipmentSetName, isNull);
      // The equipmentSet item degrades to a plain check row.
      expect(repo.capturedItems, isNotEmpty);
      expect(find.text('SESSION newsession'), findsOneWidget);
    },
  );

  testWidgets(
    'equipment picker appears for an equipment-typed template, pre-filled',
    (tester) async {
      await pumpSheet(tester);

      await tester.tap(find.text('Checklist'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Computer Check').last);
      await tester.pumpAndSettle();

      expect(find.text('Computer check'), findsOneWidget);
      expect(find.text('Primary computer'), findsOneWidget);
    },
  );

  testWidgets(
    'Begin on an equipment template links the chosen device and remembers it',
    (tester) async {
      final (repo, templateRepo) = await pumpSheetForBegin(tester);

      await tester.tap(find.text('Checklist'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Computer Check').last);
      await tester.pumpAndSettle();

      // No remembered link yet: the picker starts on None.
      expect(find.text('Computer check'), findsOneWidget);
      expect(find.text('None'), findsOneWidget);

      await tester.tap(find.text('None'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Backup computer').last);
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilledButton, 'Begin'));
      await tester.pumpAndSettle();

      expect(repo.startCalls, 1);
      expect(repo.capturedItems!.single.equipmentId, 'g2');
      expect(templateRepo.updatedEquipmentByItemId['computer-i'], 'g2');
      expect(find.text('SESSION newsession'), findsOneWidget);
    },
  );

  testWidgets('hidden built-in templates are not offered (issue #401)', (
    tester,
  ) async {
    await pumpSheet(
      tester,
      settings: MockSettingsNotifier(
        const AppSettings(
          hiddenBuiltInIds: {
            'preDiveTemplates': {'plain'},
          },
        ),
      ),
    );
    await tester.tap(
      find.byType(DropdownButtonFormField<PreDiveChecklistTemplate>),
    );
    await tester.pumpAndSettle();
    expect(find.text('BWRAF'), findsNothing);
    expect(find.text('Gear Packing'), findsWidgets);
  });

  testWidgets('says where to show a checklist when every one is hidden', (
    tester,
  ) async {
    const hint =
        'Every checklist is hidden. Show one again in '
        'Settings > Manage > Pre-Dive Checklists.';
    await pumpSheet(
      tester,
      templates: [template('plain', 'BWRAF', builtIn: true)],
      settings: MockSettingsNotifier(
        const AppSettings(
          hiddenBuiltInIds: {
            'preDiveTemplates': {'plain'},
          },
        ),
      ),
    );
    expect(find.text(hint), findsOneWidget);
  });

  testWidgets('shows no hint while a checklist is offered', (tester) async {
    await pumpSheet(tester);
    expect(find.textContaining('Every checklist is hidden'), findsNothing);
  });

  testWidgets('the hint names Settings as the navigation labels it', (
    tester,
  ) async {
    await pumpSheet(
      tester,
      locale: const Locale('es'),
      templates: [template('plain', 'BWRAF', builtIn: true)],
      settings: MockSettingsNotifier(
        const AppSettings(
          hiddenBuiltInIds: {
            'preDiveTemplates': {'plain'},
          },
        ),
      ),
    );
    expect(find.textContaining('Configuración >'), findsOneWidget);
  });

  testWidgets('Begin keeps a remembered device that is now on the wishlist '
      '(#2025)', (tester) async {
    final wishedPrimary = primaryComputer.copyWith(
      status: EquipmentStatus.wanted,
      isActive: false,
    );
    final (repo, templateRepo) = await pumpSheetForBegin(
      tester,
      gear: [wishedPrimary, backupComputer],
      rememberedId: 'g1',
    );

    await tester.tap(find.text('Checklist'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Computer Check').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Begin'));
    await tester.pumpAndSettle();

    expect(repo.startCalls, 1);
    // Hidden is not unchosen: once bought, the next session pre-fills it.
    expect(
      templateRepo.updatedEquipmentByItemId,
      isNot(contains('computer-i')),
    );
  });

  testWidgets('a chosen device that turns Wanted while the sheet is open '
      'stays chosen (#2025)', (tester) async {
    final gear = [primaryComputer, backupComputer];
    await pumpSheet(tester, gear: gear);
    await chooseComputerCheck(tester);
    // The template remembers g1, so it is pre-filled.
    expect(find.text('Primary computer'), findsOneWidget);

    gear[0] = primaryComputer.copyWith(
      status: EquipmentStatus.wanted,
      isActive: false,
    );
    ProviderScope.containerOf(
      tester.element(find.text('Computer check')),
    ).invalidate(allEquipmentProvider);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Primary computer'), findsOneWidget);
  });

  testWidgets('gear not owned is neither offered nor pre-filled (#3326)', (
    tester,
  ) async {
    // The template remembers g1, since set to Not owned.
    final rental = primaryComputer.copyWith(
      status: EquipmentStatus.notOwned,
      isActive: false,
    );
    await pumpSheet(tester, gear: [rental, backupComputer]);
    await chooseComputerCheck(tester);

    expect(find.text('Primary computer'), findsNothing);
    await tester.tap(find.text('None'));
    await tester.pumpAndSettle();
    expect(find.text('Backup computer'), findsWidgets);
    expect(find.text('Primary computer'), findsNothing);
  });
}
