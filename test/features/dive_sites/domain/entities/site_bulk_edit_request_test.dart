import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart' show Value;

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart' show DiveSitesCompanion;
import 'package:submersion/features/dive_sites/domain/entities/site_bulk_edit_request.dart';
import 'package:submersion/shared/bulk_edit/bulk_membership_editor.dart';

void main() {
  group('SiteMethodsOp.applyTo', () {
    test('add keeps order and drops duplicates', () {
      const op = SiteMethodsOp(
        mode: SiteMethodsMode.add,
        methods: [EntryMethod.shore, EntryMethod.boat],
      );
      expect(op.applyTo([EntryMethod.boat, EntryMethod.giantStride]), [
        EntryMethod.boat,
        EntryMethod.giantStride,
        EntryMethod.shore,
      ]);
    });

    test('remove drops only the named methods', () {
      const op = SiteMethodsOp(
        mode: SiteMethodsMode.remove,
        methods: [EntryMethod.boat, EntryMethod.ladder],
      );
      expect(op.applyTo([EntryMethod.boat, EntryMethod.giantStride]), [
        EntryMethod.giantStride,
      ]);
    });

    test('replace sets exactly the picked methods', () {
      const op = SiteMethodsOp(
        mode: SiteMethodsMode.replace,
        methods: [EntryMethod.jetty],
      );
      expect(op.applyTo([EntryMethod.boat]), [EntryMethod.jetty]);
    });

    test('replace with nothing clears', () {
      const op = SiteMethodsOp(mode: SiteMethodsMode.replace, methods: []);
      expect(op.applyTo([EntryMethod.boat]), isEmpty);
    });
  });

  group('SiteBulkEditRequest.isEmpty', () {
    test('an empty request reports isEmpty', () {
      expect(const SiteBulkEditRequest(siteIds: ['a']).isEmpty, isTrue);
    });

    test('a tag delta alone is not empty', () {
      const req = SiteBulkEditRequest(
        siteIds: ['a'],
        tags: MembershipDelta(['t'], []),
      );
      expect(req.isEmpty, isFalse);
    });

    test('a scalar alone is not empty', () {
      const req = SiteBulkEditRequest(
        siteIds: ['a'],
        scalars: DiveSitesCompanion(region: Value('Baja')),
      );
      expect(req.isEmpty, isFalse);
    });

    test('a methods op alone is not empty', () {
      const req = SiteBulkEditRequest(
        siteIds: ['a'],
        exitMethods: SiteMethodsOp(
          mode: SiteMethodsMode.add,
          methods: [EntryMethod.ladder],
        ),
      );
      expect(req.isEmpty, isFalse);
    });
  });
}
