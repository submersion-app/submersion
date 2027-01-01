import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_site.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_catalogue_providers.dart';

import '../../../../helpers/fake_site_catalogue.dart';
import 'catalogue_site_page_harness.dart';

/// A catalogue whose record read waits at [gate] while one is set.
class _SlowCatalogue extends FakeSiteCatalogue {
  _SlowCatalogue() : super(const [], pageSources);

  Completer<void>? gate;

  @override
  Future<CatalogueSite?> byId(String id) async {
    await gate?.future;
    return super.byId(id);
  }
}

void main() {
  testWidgets('a record that arrives with the import is not called '
      'unavailable while it is read again', (tester) async {
    // A read that takes longer than a frame, as a real one does: when the
    // import lands the page still holds the old answer, no record.
    final slow = _SlowCatalogue();
    final container = await pumpCataloguePage(
      tester,
      id: saltPier.id,
      importing: true,
      catalogue: slow,
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    slow
      ..gate = Completer<void>()
      ..sites = [saltPier];
    container.read(siteCatalogueRevisionProvider.notifier).state++;
    container.read(siteCatalogueImportingProvider.notifier).state = false;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(
      find.text('This built-in site is no longer available'),
      findsNothing,
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    slow.gate!.complete();
    await settle(tester);
    expect(find.text('Pillars covered in sponges.'), findsOneWidget);
  });
}
