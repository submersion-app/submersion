import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/pages/site_detail_page.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_dives_providers.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';

void _setMobileTestSurfaceSize(WidgetTester tester) {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(600, 900);
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

/// The bearing to shore on a site's Access card (issue #5686).
void main() {
  Future<void> pumpDetail(WidgetTester tester, DiveSite site) async {
    _setMobileTestSurfaceSize(tester);
    final overrides = await getBaseOverrides();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...overrides,
          siteProvider(site.id).overrideWith((_) async => site),
          siteLogbookDiveCountProvider(site.id).overrideWith((_) async => 0),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: SiteDetailPage(siteId: site.id),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the access card shows a bearing that is its only value', (
    tester,
  ) async {
    await pumpDetail(
      tester,
      const DiveSite(id: 's1', name: 'Octopus Hole', shoreBearingDeg: 275),
    );

    expect(find.text('Bearing to shore'), findsOneWidget);
    expect(find.text('275° West'), findsOneWidget);
  });

  testWidgets('north shows as a bearing', (tester) async {
    await pumpDetail(
      tester,
      const DiveSite(id: 's1', name: 'Octopus Hole', shoreBearingDeg: 0),
    );

    expect(find.text('000° North'), findsOneWidget);
  });

  testWidgets('a site without one shows no bearing row', (tester) async {
    await pumpDetail(
      tester,
      const DiveSite(id: 's1', name: 'Octopus Hole', parkingInfo: 'Gravel lot'),
    );

    expect(find.text('Gravel lot'), findsOneWidget);
    expect(find.text('Bearing to shore'), findsNothing);
  });
}
