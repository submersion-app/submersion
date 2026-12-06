import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/shared_library/library_edit_stamper.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/dive_log/data/services/derived_metrics_scheduler.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_classification_repository.dart';
import 'package:submersion/features/dive_sites/data/services/bulk_site_edit_service.dart';
import 'package:submersion/features/dive_sites/domain/entities/site_bulk_edit_request.dart';
import 'package:submersion/features/dive_sites/domain/entry_method_list.dart';
import 'package:submersion/shared/bulk_edit/bulk_membership_editor.dart';

import '../../../../helpers/test_database.dart';

/// Every site may be edited but 'lib', a library site the profile only
/// reads. Records each stamp instead of reaching a library store.
class _StubStamper extends LibraryEditStamper {
  final stamps = <String>[];

  /// Sites whose library the profile can no longer edit.
  final denied = <String>{};

  /// Every stamp throws, as a library store that cannot be written would.
  bool failStamps = false;

  /// Sites whose stamp alone throws.
  final failFor = <String>{};

  @override
  Future<bool> mayEdit(String siteId, {String? actingDiverId}) async =>
      siteId != 'lib' && !denied.contains(siteId);

  @override
  Future<void> stamp(
    String siteId,
    Set<String> fields, {
    String? actingDiverId,
  }) async {
    if (failStamps || failFor.contains(siteId)) {
      throw StateError('library store unavailable');
    }
    if (fields.isNotEmpty) stamps.add('$siteId:${fields.join(',')}');
  }
}

const _ts = 1000;

void main() {
  late AppDatabase db;
  late BulkSiteEditService service;
  late SiteClassificationRepository classification;

  setUp(() async {
    db = await setUpTestDatabase();
    classification = SiteClassificationRepository();
    service = BulkSiteEditService(stamper: _StubStamper());
  });
  tearDown(tearDownTestDatabase);

  Future<void> site(
    String id, {
    String? country,
    String? countryCode,
    String? region,
    String? city,
    String? hazards,
    List<EntryMethod> entry = const [],
    String? library,
  }) => db
      .into(db.diveSites)
      .insert(
        DiveSitesCompanion.insert(
          id: id,
          name: 'Site $id',
          country: Value(country),
          countryCode: Value(countryCode),
          region: Value(region),
          city: Value(city),
          hazards: Value(hazards),
          entryMethod: Value(encodeEntryMethods(entry)),
          sharedLibraryId: Value(library),
          createdAt: _ts,
          updatedAt: _ts,
        ),
      );

  Future<void> tag(String id) => db
      .into(db.tags)
      .insert(
        TagsCompanion.insert(
          id: id,
          name: 'Tag $id',
          createdAt: _ts,
          updatedAt: _ts,
        ),
      );

  Future<void> type(String id) => db
      .into(db.siteTypes)
      .insert(
        SiteTypesCompanion.insert(
          id: id,
          name: 'Type $id',
          createdAt: _ts,
          updatedAt: _ts,
        ),
      );

  Future<DiveSite> row(String id) =>
      (db.select(db.diveSites)..where((t) => t.id.equals(id))).getSingle();

  test('apply sets region on every site and leaves city alone', () async {
    await site('a', region: 'Old', city: 'La Paz');
    await site('b', city: 'Cabo');
    await service.apply(
      const SiteBulkEditRequest(
        siteIds: ['a', 'b'],
        scalars: DiveSitesCompanion(region: Value('Baja')),
      ),
    );
    expect((await row('a')).region, 'Baja');
    expect((await row('b')).region, 'Baja');
    expect((await row('a')).city, 'La Paz');
    expect((await row('b')).city, 'Cabo');
  });

  test('blank country clears country and its code', () async {
    await site('a', country: 'Mexico', countryCode: 'MX');
    await service.apply(
      const SiteBulkEditRequest(
        siteIds: ['a'],
        scalars: DiveSitesCompanion(country: Value(null)),
        countryChanged: true,
      ),
    );
    final a = await row('a');
    expect(a.country, isNull);
    expect(a.countryCode, isNull);
  });

  test('a changed country takes its code from countryCodeOnSave', () async {
    await site('a', country: 'Belize', countryCode: 'BZ');
    await service.apply(
      const SiteBulkEditRequest(
        siteIds: ['a'],
        scalars: DiveSitesCompanion(country: Value('Mexico')),
        countryChanged: true,
      ),
    );
    final a = await row('a');
    expect(a.country, 'Mexico');
    expect(a.countryCode, 'MX');
  });

  test('entry methods add merges per site', () async {
    await site('a', entry: [EntryMethod.boat]);
    await site('b', entry: [EntryMethod.shore, EntryMethod.ladder]);
    await service.apply(
      const SiteBulkEditRequest(
        siteIds: ['a', 'b'],
        entryMethods: SiteMethodsOp(
          mode: SiteMethodsMode.add,
          methods: [EntryMethod.shore],
        ),
      ),
    );
    // Stored in canonical (declaration) order, whatever order they came in.
    expect(decodeEntryMethods((await row('a')).entryMethod), [
      EntryMethod.shore,
      EntryMethod.boat,
    ]);
    expect(decodeEntryMethods((await row('b')).entryMethod), [
      EntryMethod.shore,
      EntryMethod.ladder,
    ]);
  });

  test('an unchanged site is not written', () async {
    await site('a', region: 'Baja');
    await site('b', region: 'Other');
    await service.apply(
      const SiteBulkEditRequest(
        siteIds: ['a', 'b'],
        scalars: DiveSitesCompanion(region: Value('Baja')),
      ),
    );
    expect((await row('a')).updatedAt, _ts);
    expect((await row('b')).updatedAt, isNot(_ts));
  });

  test(
    'tags on all adds to sites without it, off all removes it, left as is is untouched',
    () async {
      await site('a');
      await site('b');
      await tag('on');
      await tag('off');
      await tag('keep');
      await classification.addTagsToSites({
        'a': ['off', 'keep'],
        'b': ['on'],
      });
      await service.apply(
        const SiteBulkEditRequest(
          siteIds: ['a', 'b'],
          tags: MembershipDelta(['on'], ['off']),
        ),
      );
      final tags = await classification.getTagIdsBySite(['a', 'b']);
      expect(tags['a']!.toSet(), {'on', 'keep'});
      expect(tags['b']!.toSet(), {'on'});
    },
  );

  test('types follow the same rules as tags', () async {
    await site('a');
    await site('b');
    await type('custom-reef');
    await type('custom-wall');
    await classification.addTypesToSites({
      'a': ['custom-wall'],
    });
    await service.apply(
      const SiteBulkEditRequest(
        siteIds: ['a', 'b'],
        types: MembershipDelta(['custom-reef'], ['custom-wall']),
      ),
    );
    final types = await classification.getTypeIdsBySite(['a', 'b']);
    expect(types['a'], ['custom-reef']);
    expect(types['b'], ['custom-reef']);
  });

  test(
    'partitionEditable skips a library site the profile may not edit',
    () async {
      await site('a');
      await site('lib', library: 'L');
      final parts = await service.partitionEditable(['a', 'lib']);
      expect(parts.editable, ['a']);
      expect(parts.skipped, ['lib']);
    },
  );

  test("undo restores each site's own prior region and tags", () async {
    await site('a', region: 'One');
    await site('b', region: 'Two');
    await tag('t');
    await classification.addTagsToSites({
      'a': ['t'],
    });
    final snapshot = await service.apply(
      const SiteBulkEditRequest(
        siteIds: ['a', 'b'],
        scalars: DiveSitesCompanion(region: Value(null)),
        tags: MembershipDelta([], ['t']),
      ),
    );
    expect((await row('a')).region, isNull);
    await service.undo(snapshot);
    expect((await row('a')).region, 'One');
    expect((await row('b')).region, 'Two');
    final tags = await classification.getTagIdsBySite(['a', 'b']);
    expect(tags['a'], ['t']);
    expect(tags['b'] ?? const <String>[], isEmpty);
  });

  test('undo keeps a later change to another column', () async {
    await site('a', region: 'One');
    final snapshot = await service.apply(
      const SiteBulkEditRequest(
        siteIds: ['a'],
        scalars: DiveSitesCompanion(region: Value('Two')),
      ),
    );
    await (db.update(db.diveSites)..where((t) => t.id.equals('a'))).write(
      const DiveSitesCompanion(hazards: Value('Current')),
    );
    await service.undo(snapshot);
    final a = await row('a');
    expect(a.region, 'One');
    expect(a.hazards, 'Current');
  });

  test(
    'a library site the profile may edit is stamped after the write',
    () async {
      final stamper = _StubStamper();
      service = BulkSiteEditService(stamper: stamper);
      await site('ed', region: 'One', library: 'L');
      await service.apply(
        const SiteBulkEditRequest(
          siteIds: ['ed'],
          scalars: DiveSitesCompanion(region: Value('Two')),
        ),
      );
      expect(stamper.stamps, ['ed:region']);
    },
  );

  test('apply and undo each fire one local change notification', () async {
    await site('a', region: 'One');
    var count = 0;
    final sub = SyncEventBus.changes.listen((_) => count++);
    addTearDown(sub.cancel);
    final snapshot = await service.apply(
      const SiteBulkEditRequest(
        siteIds: ['a'],
        scalars: DiveSitesCompanion(region: Value('Two')),
      ),
    );
    await pumpEventQueue();
    expect(count, 1);
    await service.undo(snapshot);
    await pumpEventQueue();
    expect(count, 2);
  });

  group('review fixes', () {
    test('undo re-stamps the fields it puts back on a library site', () async {
      final stamper = _StubStamper();
      service = BulkSiteEditService(stamper: stamper);
      await site('ed', region: 'One', library: 'L');
      final snapshot = await service.apply(
        const SiteBulkEditRequest(
          siteIds: ['ed'],
          scalars: DiveSitesCompanion(region: Value('Two')),
        ),
      );
      await service.undo(snapshot);
      expect(stamper.stamps, ['ed:region', 'ed:region']);
    });

    test('undo leaves a site the edit did not write alone', () async {
      await site('a', country: 'Mexico', countryCode: 'MX');
      await site('b', country: 'Belize', countryCode: 'BZ');
      final snapshot = await service.apply(
        const SiteBulkEditRequest(
          siteIds: ['a', 'b'],
          scalars: DiveSitesCompanion(country: Value('Mexico')),
          countryChanged: true,
        ),
      );
      // A sync lands on the site the edit skipped.
      await (db.update(db.diveSites)..where((t) => t.id.equals('a'))).write(
        const DiveSitesCompanion(country: Value('Honduras')),
      );
      await service.undo(snapshot);
      expect((await row('a')).country, 'Honduras');
      expect((await row('b')).country, 'Belize');
    });

    test('undo keeps a sync change in a column it left unchanged on a '
        'site', () async {
      await site('a', country: 'Mexico', countryCode: 'MX', region: 'One');
      await site('b', country: 'Belize', countryCode: 'BZ');
      final snapshot = await service.apply(
        const SiteBulkEditRequest(
          siteIds: ['a', 'b'],
          scalars: DiveSitesCompanion(
            country: Value('Mexico'),
            region: Value('Baja'),
          ),
          countryChanged: true,
        ),
      );
      await (db.update(db.diveSites)..where((t) => t.id.equals('a'))).write(
        const DiveSitesCompanion(country: Value('Honduras')),
      );
      await service.undo(snapshot);
      final a = await row('a');
      expect(a.region, 'One');
      expect(a.country, 'Honduras');
      expect((await row('b')).country, 'Belize');
    });

    test('undo leaves a library site the profile may no longer edit', () async {
      final stamper = _StubStamper();
      service = BulkSiteEditService(stamper: stamper);
      await site('ed', region: 'One', library: 'L');
      final snapshot = await service.apply(
        const SiteBulkEditRequest(
          siteIds: ['ed'],
          scalars: DiveSitesCompanion(region: Value('Two')),
        ),
      );
      stamper.denied.add('ed');
      await service.undo(snapshot);
      expect((await row('ed')).region, 'Two');
    });

    test('undo survives a site and a tag deleted after the edit', () async {
      await site('a');
      await site('b');
      await tag('t');
      await tag('u');
      await classification.addTagsToSites({
        'a': ['t', 'u'],
        'b': ['t', 'u'],
      });
      final snapshot = await service.apply(
        const SiteBulkEditRequest(
          siteIds: ['a', 'b'],
          tags: MembershipDelta([], ['t', 'u']),
        ),
      );
      await (db.delete(db.diveSites)..where((t) => t.id.equals('b'))).go();
      await (db.delete(db.tags)..where((t) => t.id.equals('u'))).go();
      await service.undo(snapshot);
      final tags = await classification.getTagIdsBySite(['a']);
      expect(tags['a'], ['t']);
    });

    test('a tag-only edit does not write the site row', () async {
      await site('a');
      await tag('t');
      await service.apply(
        const SiteBulkEditRequest(
          siteIds: ['a'],
          tags: MembershipDelta(['t'], []),
        ),
      );
      expect((await row('a')).updatedAt, _ts);
    });

    test('a selection over 500 sites is written in full', () async {
      final ids = [for (var i = 0; i < 600; i++) 's$i'];
      for (final id in ids) {
        await site(id);
      }
      await tag('t');
      final snapshot = await service.apply(
        SiteBulkEditRequest(
          siteIds: ids,
          scalars: const DiveSitesCompanion(region: Value('Baja')),
          tags: const MembershipDelta(['t'], []),
        ),
      );
      expect((await row('s599')).region, 'Baja');
      final tags = await classification.getTagIdsBySite(['s599']);
      expect(tags['s599'], ['t']);
      expect(snapshot.changedSiteCount, 600);
    });

    test(
      'tags are stamped only on library sites whose links changed',
      () async {
        final stamper = _StubStamper();
        service = BulkSiteEditService(stamper: stamper);
        await site('l1', library: 'L');
        await site('l2', library: 'L');
        await tag('t');
        await classification.addTagsToSites({
          'l1': ['t'],
        });
        await service.apply(
          const SiteBulkEditRequest(
            siteIds: ['l1', 'l2'],
            tags: MembershipDelta(['t'], []),
          ),
        );
        expect(stamper.stamps, ['l2:tags']);
      },
    );

    test('a method name this build does not know is kept', () async {
      await site('a');
      await (db.update(db.diveSites)..where((t) => t.id.equals('a'))).write(
        const DiveSitesCompanion(entryMethod: Value('boat,hovercraft')),
      );
      await service.apply(
        const SiteBulkEditRequest(
          siteIds: ['a'],
          entryMethods: SiteMethodsOp(
            mode: SiteMethodsMode.add,
            methods: [EntryMethod.shore],
          ),
        ),
      );
      expect((await row('a')).entryMethod, 'shore,boat,hovercraft');
    });

    test('an add that changes no method does not write the site', () async {
      await site('a', entry: [EntryMethod.boat]);
      final snapshot = await service.apply(
        const SiteBulkEditRequest(
          siteIds: ['a'],
          entryMethods: SiteMethodsOp(
            mode: SiteMethodsMode.add,
            methods: [EntryMethod.boat],
          ),
        ),
      );
      expect((await row('a')).updatedAt, _ts);
      expect(snapshot.changedSiteCount, 0);
    });

    test('apply skips a library site the profile may not edit', () async {
      await site('lib', region: 'Kept', library: 'L');
      await service.apply(
        const SiteBulkEditRequest(
          siteIds: ['lib'],
          scalars: DiveSitesCompanion(region: Value('Baja')),
        ),
      );
      expect((await row('lib')).region, 'Kept');
    });
  });

  group('Copilot review', () {
    test('a failed library stamp still returns, notifies and undoes', () async {
      final stamper = _StubStamper()..failStamps = true;
      service = BulkSiteEditService(stamper: stamper);
      await site('ed', region: 'One', library: 'L');
      var count = 0;
      final sub = SyncEventBus.changes.listen((_) => count++);
      addTearDown(sub.cancel);
      final snapshot = await service.apply(
        const SiteBulkEditRequest(
          siteIds: ['ed'],
          scalars: DiveSitesCompanion(region: Value('Two')),
        ),
      );
      expect((await row('ed')).region, 'Two');
      await service.undo(snapshot);
      await pumpEventQueue();
      expect((await row('ed')).region, 'One');
      expect(count, 2);
    });

    test('partitionEditable leaves out a site that no longer exists', () async {
      await site('a');
      final parts = await service.partitionEditable(['a', 'gone']);
      expect(parts.editable, ['a']);
      expect(parts.skipped, isEmpty);
    });

    test('an exit add on a site whose exits mirror its entry starts from '
        'the entry', () async {
      await site('a', entry: [EntryMethod.boat]);
      await service.apply(
        const SiteBulkEditRequest(
          siteIds: ['a'],
          exitMethods: SiteMethodsOp(
            mode: SiteMethodsMode.add,
            methods: [EntryMethod.ladder],
          ),
        ),
      );
      final a = await row('a');
      expect(a.entryMethod, 'boat');
      expect(a.exitMethod, 'boat,ladder');
    });

    test(
      'an exit add the mirrored entry already holds changes nothing',
      () async {
        await site('a', entry: [EntryMethod.boat]);
        final snapshot = await service.apply(
          const SiteBulkEditRequest(
            siteIds: ['a'],
            exitMethods: SiteMethodsOp(
              mode: SiteMethodsMode.add,
              methods: [EntryMethod.boat],
            ),
          ),
        );
        expect((await row('a')).exitMethod, isNull);
        expect(snapshot.changedSiteCount, 0);
      },
    );

    test('exits made equal to the entry go back to mirroring it', () async {
      await site('a', entry: [EntryMethod.boat]);
      await (db.update(db.diveSites)..where((t) => t.id.equals('a'))).write(
        const DiveSitesCompanion(exitMethod: Value('ladder')),
      );
      await service.apply(
        const SiteBulkEditRequest(
          siteIds: ['a'],
          exitMethods: SiteMethodsOp(
            mode: SiteMethodsMode.replace,
            methods: [EntryMethod.boat],
          ),
        ),
      );
      expect((await row('a')).exitMethod, isNull);
    });
  });

  group('xhigh review', () {
    test('an exit edit keeps exit names this build does not know', () async {
      await site('a', entry: [EntryMethod.boat]);
      await (db.update(db.diveSites)..where((t) => t.id.equals('a'))).write(
        const DiveSitesCompanion(exitMethod: Value('hovercraft')),
      );
      await service.apply(
        const SiteBulkEditRequest(
          siteIds: ['a'],
          exitMethods: SiteMethodsOp(
            mode: SiteMethodsMode.add,
            methods: [EntryMethod.ladder],
          ),
        ),
      );
      expect((await row('a')).exitMethod, 'ladder,hovercraft');
    });

    test('exits equal to the entry but for an unknown name are kept', () async {
      await site('a', entry: [EntryMethod.boat]);
      await (db.update(db.diveSites)..where((t) => t.id.equals('a'))).write(
        const DiveSitesCompanion(exitMethod: Value('ladder,hovercraft')),
      );
      await service.apply(
        const SiteBulkEditRequest(
          siteIds: ['a'],
          exitMethods: SiteMethodsOp(
            mode: SiteMethodsMode.replace,
            methods: [EntryMethod.boat],
          ),
        ),
      );
      expect((await row('a')).exitMethod, 'boat,hovercraft');
    });
  });

  group('Copilot second review', () {
    test(
      'a water type change sweeps derived metrics on apply and undo',
      () async {
        final scheduler = DerivedMetricsScheduler.instance;
        final wasEnabled = DerivedMetricsScheduler.enabled;
        var sweeps = 0;
        DerivedMetricsScheduler.enabled = false;
        scheduler.requestListener = (ids, force) {
          if (ids.isEmpty) sweeps++;
        };
        addTearDown(() {
          scheduler.requestListener = null;
          DerivedMetricsScheduler.enabled = wasEnabled;
        });
        await site('a');
        final snapshot = await service.apply(
          const SiteBulkEditRequest(
            siteIds: ['a'],
            scalars: DiveSitesCompanion(waterType: Value('fresh')),
          ),
        );
        expect(sweeps, 1);
        await service.undo(snapshot);
        expect(sweeps, 2);
        // A region-only edit asks for none.
        await service.apply(
          const SiteBulkEditRequest(
            siteIds: ['a'],
            scalars: DiveSitesCompanion(region: Value('Baja')),
          ),
        );
        expect(sweeps, 2);
      },
    );

    test(
      'an exit no-op on a mirrored site keeps it mirroring a new entry',
      () async {
        await site('a', entry: [EntryMethod.boat]);
        await service.apply(
          const SiteBulkEditRequest(
            siteIds: ['a'],
            entryMethods: SiteMethodsOp(
              mode: SiteMethodsMode.add,
              methods: [EntryMethod.shore],
            ),
            exitMethods: SiteMethodsOp(
              mode: SiteMethodsMode.add,
              methods: [EntryMethod.boat],
            ),
          ),
        );
        final a = await row('a');
        expect(a.entryMethod, 'shore,boat');
        expect(a.exitMethod, isNull);
      },
    );

    test('one library stamp failing still stamps the other sites', () async {
      final stamper = _StubStamper()..failFor.add('l1');
      service = BulkSiteEditService(stamper: stamper);
      await site('l1', region: 'One', library: 'L');
      await site('l2', region: 'One', library: 'L');
      await service.apply(
        const SiteBulkEditRequest(
          siteIds: ['l1', 'l2'],
          scalars: DiveSitesCompanion(region: Value('Two')),
        ),
      );
      expect(stamper.stamps, ['l2:region']);
    });
  });
}
