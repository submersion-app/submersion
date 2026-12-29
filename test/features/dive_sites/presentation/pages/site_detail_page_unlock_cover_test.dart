import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/site_detail_sections.dart';

import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/site_hero_band.dart';
import 'package:submersion/features/media/domain/cover_owner.dart';
import 'package:submersion/features/media/presentation/providers/cover_photo_providers.dart';
import 'package:submersion/features/media/presentation/widgets/cover_band.dart';
import 'package:submersion/features/media/presentation/widgets/cover_editor.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../../../../helpers/mock_providers.dart' show Override;
import '../../../media/presentation/support/media_widget_harness.dart';
import 'site_detail_page_unlock_harness.dart';

/// The cover band at the top of Site Details while the header block is
/// edited (issue #5906): the block's editor shows the cover with its
/// controls, so the band at the top does not show it a second time.
void main() {
  final l = AppLocalizationsEn();
  final site = harnessSite.copyWith(coverMediaId: 'm1');
  const ref = (owner: CoverOwner.site, ownerId: 's1');

  List<Override> coverOverrides() => [
    mediaResolverOverride(),
    coverMediaProvider((
      owner: CoverOwner.site,
      ownerId: 's1',
      mediaId: 'm1',
    )).overrideWith((_) async => testMediaItem(id: 'm1', siteId: 's1')),
    coverCandidatesProvider(
      ref,
    ).overrideWith((_) async => [testMediaItem(id: 'm1', siteId: 's1')]),
  ];

  Future<void> openHeader(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.lock_outline));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byTooltip(
        l.recordEdit_editCardTooltip(l.diveSites_detail_section_header),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the map keeps its state as it moves from the band to the map '
      'card', (tester) async {
    await pumpSitePage(
      tester,
      site: site.copyWith(location: const GeoPoint(12.1, -68.3)),
      // The cards only a located site shows, off, so the page settles.
      settings: AppSettings(
        siteDetailSections: [
          for (final s in SiteDetailSectionConfig.defaultSections)
            if (const {
              SiteDetailSectionId.tide,
              SiteDetailSectionId.reefHealth,
              SiteDetailSectionId.features,
            }.contains(s.id))
              s.copyWith(visible: false)
            else
              s,
        ],
      ),
      extra: coverOverrides(),
    );
    expect(
      find.descendant(
        of: find.byType(SiteHeroBand),
        matching: find.byType(FlutterMap),
      ),
      findsOneWidget,
    );
    final before = tester.state(find.byType(FlutterMap));

    await openHeader(tester);

    // Moved into the map card, not rebuilt: no tiles fetched again.
    expect(find.byType(SiteHeroBand), findsNothing);
    expect(tester.state(find.byType(FlutterMap)), same(before));
  });

  testWidgets('unlocked, the band stays until the header block opens', (
    tester,
  ) async {
    await pumpSitePage(tester, site: site, extra: coverOverrides());
    expect(find.byType(SiteHeroBand), findsOneWidget);

    await openHeader(tester);

    expect(find.byType(CoverEditor<DiveSite>), findsOneWidget);
    expect(find.byType(SiteHeroBand), findsNothing);
    // The editor's band is the only one.
    expect(find.byType(CoverBand), findsOneWidget);
  });
}
