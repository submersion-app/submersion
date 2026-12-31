import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_site.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_catalogue_gap_providers.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_catalogue_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/sync_identity_provider.dart';
import 'package:submersion/features/settings/presentation/providers/sync_success_provider.dart';

import '../../../../helpers/fake_site_catalogue.dart';
import '../../../../helpers/shared_items_fixture.dart';
import '../../../../helpers/test_database.dart';

/// The site catch-up's start (issue #5218): once the site catalogue is
/// read, and with sync set up only after a pull completed.
const _record = CatalogueSite(
  id: 'r1',
  name: 'SS Thistlegorm',
  maxDepth: 32,
  source: 'ukho',
);

final _diver = StateProvider<String?>((ref) => 'd1');

void main() {
  late SiteRepository sites;

  setUp(() async {
    final db = await setUpTestDatabase();
    await seedDivers(db, ['d1']);
    sites = SiteRepository();
    await sites.createSite(
      const DiveSite(
        id: 's1',
        diverId: 'd1',
        name: 'Thistlegorm',
        catalogueId: 'r1',
      ),
    );
  });
  tearDown(tearDownTestDatabase);

  ProviderContainer container({required bool syncOn, required bool pulled}) {
    final c = ProviderContainer(
      overrides: [
        siteCatalogueProvider.overrideWithValue(
          FakeSiteCatalogue(const [_record])
            ..generated = DateTime.utc(2026, 11, 17),
        ),
        syncIdentityProvider.overrideWith((ref) => syncOn ? 's3|a' : ''),
        syncRunsProvider.overrideWith(
          (ref) => (started: pulled ? 1 : 0, completed: pulled ? 1 : 0),
        ),
        validatedCurrentDiverIdProvider.overrideWith(
          (ref) async => ref.watch(_diver),
        ),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  Future<bool> seeded() async =>
      (await sites.getSiteById('s1'))!.catalogueAnswers.seen.isNotEmpty;

  test('runs at once with sync off', () async {
    final c = container(syncOn: false, pulled: false);
    await c.read(siteCatalogueDateProvider.future);
    await c.read(siteCatalogueSeenCatchUpProvider).idle;
    expect(await seeded(), isTrue);
  });

  test('waits for a completed pull', () async {
    final c = container(syncOn: true, pulled: false);
    await c.read(siteCatalogueDateProvider.future);
    await c.read(siteCatalogueSeenCatchUpProvider).idle;
    expect(await seeded(), isFalse);
  });

  test('runs again when the diver changes', () async {
    final c = container(syncOn: false, pulled: false);
    await c.read(siteCatalogueDateProvider.future);
    final gate = c.read(siteCatalogueSeenCatchUpProvider);
    await gate.idle;
    // A link made since, for instance by another profile's adoption.
    await sites.createSite(
      const DiveSite(
        id: 's2',
        diverId: 'd1',
        name: 'Thistlegorm too',
        catalogueId: 'r1',
      ),
    );
    c.read(_diver.notifier).state = 'd2';
    await c.read(validatedCurrentDiverIdProvider.future);
    await Future<void>.delayed(Duration.zero);
    await gate.idle;
    expect((await sites.getSiteById('s2'))!.catalogueAnswers.seen, isNotEmpty);
  });
}
