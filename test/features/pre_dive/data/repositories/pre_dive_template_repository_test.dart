import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/pre_dive/data/repositories/pre_dive_template_repository.dart';
import 'package:submersion/features/pre_dive/domain/entities/pre_dive_checklist_template.dart'
    as domain;
import 'package:submersion/features/pre_dive/domain/entities/pre_dive_checklist_template_section.dart'
    as domain;

import '../../../../helpers/test_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late PreDiveTemplateRepository repository;

  setUp(() async {
    await setUpTestDatabase();
    repository = PreDiveTemplateRepository();
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  Future<int> tombstoneCount(String entityType, String recordId) async {
    final db = DatabaseService.instance.database;
    final rows = await db
        .customSelect(
          'SELECT COUNT(*) AS n FROM deletion_log '
          'WHERE entity_type = ? AND record_id = ?',
          variables: [Variable(entityType), Variable(recordId)],
        )
        .get();
    return rows.first.read<int>('n');
  }

  domain.PreDiveChecklistTemplate template({String name = 'BWRAF'}) {
    final now = DateTime.now();
    return domain.PreDiveChecklistTemplate(
      id: '',
      name: name,
      createdAt: now,
      updatedAt: now,
    );
  }

  /// Seeds a real equipment row for a template item to link to.
  ///
  /// equipment_id is deliberately a plain nullable column with no SQL-level
  /// foreign key (built-in templates are reseeded on every open, and a real
  /// FK breaks isolated migration fixtures that omit the equipment table), so
  /// nothing in the schema forces this row to exist. It is seeded anyway
  /// because these tests assert the application-level link round-trips
  /// against a row that genuinely exists.
  Future<void> seedEquipment(String id) async {
    final db = DatabaseService.instance.database;
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.customStatement(
      'INSERT INTO equipment (id, name, type, created_at, updated_at) '
      'VALUES (?, ?, ?, ?, ?)',
      [id, id, 'other', now, now],
    );
  }

  domain.PreDiveChecklistTemplateItem item(
    String templateId,
    String title, {
    int order = 0,
  }) {
    final now = DateTime.now();
    return domain.PreDiveChecklistTemplateItem(
      id: '',
      templateId: templateId,
      title: title,
      sortOrder: order,
      createdAt: now,
      updatedAt: now,
    );
  }

  test('creates with generated id and reads back', () async {
    final created = await repository.createTemplate(template());
    expect(created.id, isNotEmpty);
    // beforeOpen seeds the four built-ins; user templates come after them.
    final all = await repository.getAllTemplates();
    final userTemplates = all.where((t) => !t.isBuiltIn).toList();
    expect(userTemplates, hasLength(1));
    expect(userTemplates.first.name, 'BWRAF');
  });

  test('saveItems round-trips typed fields sorted by order', () async {
    final tpl = await repository.createTemplate(template());
    await repository.saveItems(tpl.id, [
      item(tpl.id, 'Assemble', order: 0),
      item(tpl.id, 'Cell 1', order: 1).copyWith(
        itemType: domain.PreDiveItemType.value,
        valueLabel: 'mV',
        valueUnit: 'mV',
        valueMin: 8.5,
        valueMax: 13.0,
        isRequired: true,
        valueOptional: true,
      ),
    ]);
    final items = await repository.getItemsForTemplate(tpl.id);
    expect(items.map((i) => i.title).toList(), ['Assemble', 'Cell 1']);
    expect(items[1].itemType, domain.PreDiveItemType.value);
    expect(items[1].valueMin, 8.5);
    expect(items[1].isRequired, isTrue);
    expect(items[1].valueOptional, isTrue);
    expect(items[0].valueOptional, isFalse);

    // A duplicate keeps the choice (issue #6271).
    final copy = await repository.cloneTemplate(tpl.id, newName: 'Copy');
    final copied = await repository.getItemsForTemplate(copy.id);
    expect(copied[1].valueOptional, isTrue);
  });

  test('saveItems round-trips the remembered equipment link', () async {
    await seedEquipment('g1');
    final tpl = await repository.createTemplate(template());
    await repository.saveItems(tpl.id, [
      item(
        tpl.id,
        'Computer check',
      ).copyWith(itemType: domain.PreDiveItemType.equipment, equipmentId: 'g1'),
    ]);
    final items = await repository.getItemsForTemplate(tpl.id);
    expect(items.single.itemType, domain.PreDiveItemType.equipment);
    expect(items.single.equipmentId, 'g1');
  });

  test(
    'updateItemEquipment persists the choice without touching content',
    () async {
      await seedEquipment('g1');
      final tpl = await repository.createTemplate(template());
      await repository.saveItems(tpl.id, [
        item(
          tpl.id,
          'Computer check',
        ).copyWith(itemType: domain.PreDiveItemType.equipment),
      ]);
      final saved = await repository.getItemsForTemplate(tpl.id);
      expect(saved.single.equipmentId, isNull);

      await repository.updateItemEquipment(saved.single.id, 'g1');
      final updated = await repository.getItemsForTemplate(tpl.id);
      expect(updated.single.equipmentId, 'g1');
      expect(updated.single.title, 'Computer check');

      await repository.updateItemEquipment(saved.single.id, null);
      final cleared = await repository.getItemsForTemplate(tpl.id);
      expect(cleared.single.equipmentId, isNull);
    },
  );

  test(
    'updateItemEquipment is allowed on built-in templates, unlike saveItems',
    () async {
      await seedEquipment('g1');
      final builtIn = await repository.createTemplate(
        template(name: 'Built-in').copyWith(isBuiltIn: true, builtinKey: 'k'),
      );
      // saveItems itself rejects built-ins; seed the item with a direct
      // write so this test isolates updateItemEquipment's own guard-free
      // behavior.
      final db = DatabaseService.instance.database;
      final now = DateTime.now().millisecondsSinceEpoch;
      await db.customStatement(
        'INSERT INTO pre_dive_checklist_template_items '
        '(id, template_id, title, created_at, updated_at) '
        "VALUES ('bi1', '${builtIn.id}', 'Computer check', $now, $now)",
      );

      await repository.updateItemEquipment('bi1', 'g1');
      final items = await repository.getItemsForTemplate(builtIn.id);
      expect(items.single.equipmentId, 'g1');
    },
  );

  test('deleteTemplate tombstones the template and each item', () async {
    final tpl = await repository.createTemplate(template());
    await repository.saveItems(tpl.id, [
      item(tpl.id, 'One'),
      item(tpl.id, 'Two', order: 1),
    ]);
    final items = await repository.getItemsForTemplate(tpl.id);
    await repository.deleteTemplate(tpl.id);
    expect(await tombstoneCount('preDiveChecklistTemplates', tpl.id), 1);
    for (final it in items) {
      expect(await tombstoneCount('preDiveChecklistTemplateItems', it.id), 1);
    }
    final remaining = await repository.getAllTemplates();
    expect(remaining.where((t) => !t.isBuiltIn), isEmpty);
  });

  test('built-in templates reject update, delete, and saveItems', () async {
    final created = await repository.createTemplate(
      template(name: 'Built-in').copyWith(isBuiltIn: true, builtinKey: 'k'),
    );
    expect(
      () => repository.updateTemplate(created.copyWith(name: 'X')),
      throwsStateError,
    );
    expect(() => repository.deleteTemplate(created.id), throwsStateError);
    expect(() => repository.saveItems(created.id, const []), throwsStateError);
  });

  test('cloneTemplate copies items as an editable user template', () async {
    final builtIn = await repository.createTemplate(
      template(name: 'CCR Build').copyWith(isBuiltIn: true, builtinKey: 'ccr'),
    );
    final user = await repository.createTemplate(template(name: 'Mine'));
    await repository.saveItems(user.id, [item(user.id, 'Step 1')]);
    final clone = await repository.cloneTemplate(
      user.id,
      newName: 'Mine (copy)',
    );
    expect(clone.id, isNot(user.id));
    expect(clone.isBuiltIn, isFalse);
    expect(clone.builtinKey, isNull);
    final cloneItems = await repository.getItemsForTemplate(clone.id);
    expect(cloneItems.single.title, 'Step 1');
    expect(cloneItems.single.templateId, clone.id);
    // Built-in templates are clonable too (metadata only, no items yet).
    final builtInClone = await repository.cloneTemplate(
      builtIn.id,
      newName: 'CCR (copy)',
    );
    expect(builtInClone.isBuiltIn, isFalse);
  });

  test(
    'getAllTemplates scopes by diver but always includes built-ins',
    () async {
      // Minimal diver rows so the diver_id FK resolves.
      final db = DatabaseService.instance.database;
      for (final diverId in ['diver-1', 'diver-2']) {
        await db.customStatement(
          'INSERT INTO divers (id, name, created_at, updated_at) '
          "VALUES ('$diverId', '$diverId', 0, 0)",
        );
      }
      await repository.createTemplate(
        template(
          name: 'Global built-in',
        ).copyWith(isBuiltIn: true, builtinKey: 'g'),
      );
      await repository.createTemplate(
        template(name: 'Mine').copyWith(diverId: 'diver-1'),
      );
      await repository.createTemplate(
        template(name: 'Theirs').copyWith(diverId: 'diver-2'),
      );
      final mine = await repository.getAllTemplates(diverId: 'diver-1');
      final names = mine.map((t) => t.name).toSet();
      expect(names, containsAll({'Global built-in', 'Mine'}));
      expect(names, isNot(contains('Theirs')));
    },
  );

  group('cell linearity link (#986)', () {
    domain.PreDiveChecklistTemplateItem linked(
      String templateId, {
      required String id,
      required String title,
      domain.PreDiveItemType type = domain.PreDiveItemType.value,
      String? sourceItemId,
      int order = 0,
    }) {
      final now = DateTime.now();
      return domain.PreDiveChecklistTemplateItem(
        id: id,
        templateId: templateId,
        title: title,
        sortOrder: order,
        itemType: type,
        sourceItemId: sourceItemId,
        createdAt: now,
        updatedAt: now,
      );
    }

    test('saveItems persists sourceItemId', () async {
      final tpl = await repository.createTemplate(template());
      await repository.saveItems(tpl.id, [
        linked(tpl.id, id: 'air1', title: 'Cell 1 mV in air'),
        linked(
          tpl.id,
          id: 'o2-1',
          title: 'Cell 1 mV in O2',
          type: domain.PreDiveItemType.cellLinearity,
          sourceItemId: 'air1',
          order: 1,
        ),
      ]);
      final items = await repository.getItemsForTemplate(tpl.id);
      final linearity = items.firstWhere((i) => i.id == 'o2-1');
      expect(linearity.sourceItemId, 'air1');
      expect(linearity.itemType, domain.PreDiveItemType.cellLinearity);
    });

    test('cloneTemplate remaps the link to the new ids', () async {
      final tpl = await repository.createTemplate(template());
      await repository.saveItems(tpl.id, [
        linked(tpl.id, id: 'air1', title: 'Cell 1 mV in air'),
        linked(
          tpl.id,
          id: 'o2-1',
          title: 'Cell 1 mV in O2',
          type: domain.PreDiveItemType.cellLinearity,
          sourceItemId: 'air1',
          order: 1,
        ),
      ]);

      final clone = await repository.cloneTemplate(tpl.id, newName: 'My CCR');
      final items = await repository.getItemsForTemplate(clone.id);
      final air = items.firstWhere((i) => i.title == 'Cell 1 mV in air');
      final linearity = items.firstWhere((i) => i.title == 'Cell 1 mV in O2');

      expect(air.id, isNot('air1'), reason: 'the clone gets fresh ids');
      expect(
        linearity.sourceItemId,
        air.id,
        reason: 'the link must follow the remap, not dangle at the old id',
      );
    });
  });

  group('sections (#3360)', () {
    test('createSection appends at the end of the template order', () async {
      final tpl = await repository.createTemplate(template());
      final a = await repository.createSection(
        templateId: tpl.id,
        title: 'Assembly',
      );
      final b = await repository.createSection(
        templateId: tpl.id,
        title: 'Cells',
      );
      expect(a.sortOrder, 0);
      expect(b.sortOrder, 1);
      final sections = await repository.getSectionsForTemplate(tpl.id);
      expect(sections.map((s) => s.title).toList(), ['Assembly', 'Cells']);
    });

    test('renameSection updates the title only', () async {
      final tpl = await repository.createTemplate(template());
      final section = await repository.createSection(
        templateId: tpl.id,
        title: 'Assembly',
      );
      await repository.renameSection(section.id, 'Assembly checks');
      final sections = await repository.getSectionsForTemplate(tpl.id);
      expect(sections.single.title, 'Assembly checks');
      expect(sections.single.id, section.id);
    });

    test('reorderSections persists the new order', () async {
      final tpl = await repository.createTemplate(template());
      final a = await repository.createSection(templateId: tpl.id, title: 'A');
      final b = await repository.createSection(templateId: tpl.id, title: 'B');
      await repository.reorderSections(tpl.id, [b.id, a.id]);
      final sections = await repository.getSectionsForTemplate(tpl.id);
      expect(sections.map((s) => s.title).toList(), ['B', 'A']);
    });

    test('saveSections inserts new, renames kept, and tombstones removed '
        'sections', () async {
      final tpl = await repository.createTemplate(template());
      final existing = await repository.createSection(
        templateId: tpl.id,
        title: 'Assembly',
      );
      final toRemove = await repository.createSection(
        templateId: tpl.id,
        title: 'Obsolete',
      );

      await repository.saveSections(tpl.id, [
        existing.copyWith(title: 'Assembly checks'),
        existing.copyWith(
          id: '',
          title: 'Cells',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
      ]);

      final sections = await repository.getSectionsForTemplate(tpl.id);
      expect(sections.map((s) => s.title).toList(), [
        'Assembly checks',
        'Cells',
      ]);
      expect(sections.first.id, existing.id);
      expect(
        await tombstoneCount('preDiveChecklistTemplateSections', toRemove.id),
        1,
      );
    });

    test('saveSections rejects built-in templates', () async {
      final tpl = await repository.createTemplate(
        template().copyWith(isBuiltIn: true),
      );

      expect(
        () => repository.saveSections(tpl.id, [
          domain.PreDiveChecklistTemplateSection(
            id: '',
            templateId: tpl.id,
            title: 'Assembly',
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          ),
        ]),
        throwsStateError,
      );
    });

    test('deleteSection sets item.sectionId to null, not delete', () async {
      final tpl = await repository.createTemplate(template());
      final section = await repository.createSection(
        templateId: tpl.id,
        title: 'Assembly',
      );
      await repository.saveItems(tpl.id, [
        item(tpl.id, 'Check O-rings').copyWith(sectionId: section.id),
      ]);

      await repository.deleteSection(section.id);

      expect(await repository.getSectionsForTemplate(tpl.id), isEmpty);
      final survivors = await repository.getItemsForTemplate(tpl.id);
      expect(survivors, hasLength(1));
      expect(survivors.single.sectionId, isNull);
    });

    test('deleteTemplate also removes and tombstones its sections', () async {
      final tpl = await repository.createTemplate(template());
      final section = await repository.createSection(
        templateId: tpl.id,
        title: 'Empty',
      );

      await repository.deleteTemplate(tpl.id);

      expect(await repository.getSectionsForTemplate(tpl.id), isEmpty);
      expect(
        await tombstoneCount('preDiveChecklistTemplateSections', section.id),
        1,
      );
    });

    test(
      'findOrCreateSectionId matches an existing title case-insensitively',
      () async {
        final tpl = await repository.createTemplate(template());
        final created = await repository.createSection(
          templateId: tpl.id,
          title: 'Cells',
        );
        final resolved = await repository.findOrCreateSectionId(
          tpl.id,
          'cells',
        );
        expect(resolved, created.id);
        expect(await repository.getSectionsForTemplate(tpl.id), hasLength(1));
      },
    );

    test('createSection, renameSection and deleteSection reject built-in '
        'templates', () async {
      final builtIn = await repository.createTemplate(
        template(name: 'Built-in').copyWith(isBuiltIn: true, builtinKey: 'k'),
      );
      expect(
        () => repository.createSection(templateId: builtIn.id, title: 'X'),
        throwsStateError,
      );

      // createSection itself rejects built-ins, so seed the section with a
      // direct write to isolate renameSection/deleteSection's own guards --
      // the same technique the updateItemEquipment test above uses.
      final db = DatabaseService.instance.database;
      final now = DateTime.now().millisecondsSinceEpoch;
      await db.customStatement(
        'INSERT INTO pre_dive_checklist_template_sections '
        '(id, template_id, title, sort_order, created_at, updated_at) '
        "VALUES ('bs1', '${builtIn.id}', 'Assembly', 0, $now, $now)",
      );

      expect(
        () => repository.renameSection('bs1', 'Renamed'),
        throwsStateError,
      );
      expect(() => repository.deleteSection('bs1'), throwsStateError);
    });

    test(
      'cloneTemplate copies sections as new rows, remapping items',
      () async {
        final tpl = await repository.createTemplate(template());
        final section = await repository.createSection(
          templateId: tpl.id,
          title: 'Assembly',
        );
        await repository.saveItems(tpl.id, [
          item(tpl.id, 'Step 1').copyWith(sectionId: section.id),
        ]);

        final clone = await repository.cloneTemplate(tpl.id, newName: 'Copy');

        final cloneSections = await repository.getSectionsForTemplate(clone.id);
        expect(cloneSections.single.title, 'Assembly');
        expect(
          cloneSections.single.id,
          isNot(section.id),
          reason: 'the clone gets its own section row, not a shared one',
        );
        final cloneItems = await repository.getItemsForTemplate(clone.id);
        expect(cloneItems.single.sectionId, cloneSections.single.id);
      },
    );
  });
}
