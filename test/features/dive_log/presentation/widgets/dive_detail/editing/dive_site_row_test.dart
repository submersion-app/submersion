import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/providers/location_service_provider.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/location_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_header_fields.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_site_assignment.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_site_row.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_area_anchor_repository.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/models/new_site_seed.dart';
import 'package:submersion/features/dive_sites/domain/models/site_area_anchor.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_catalogue_providers.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_suggestion_providers.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/site_picker/site_picker_sheet.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../../../../helpers/fake_site_catalogue.dart';
import '../../../../../../helpers/mock_providers.dart';
import '../../../support/fake_matching_service.dart';

/// Where the suggestion from [suggestionFor] found the dive: its photos.
const _photo = GeoPoint(20.5, -87.25);

/// Device GPS that counts how often it is asked and never has a fix.
class _CountingLocationService implements LocationService {
  int asked = 0;

  @override
  Future<LocationResult?> getCurrentLocation({
    bool includeGeocoding = true,
    Duration timeout = const Duration(seconds: 15),
    String languageCode = LocationService.defaultLanguageCode,
  }) async {
    asked++;
    return null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A dive in no trip: its area is never known.
class _NoAnchors extends SiteAreaAnchorRepository {
  @override
  Future<SiteAreaAnchor?> forDive({
    required DateTime at,
    String? tripId,
    String? diverId,
    List<String> excludeDiveIds = const [],
  }) async => null;
}

/// The site picker of a dive's sitting: where it opens, and where a new site
/// made from it starts (issues #5620 and #5627).
void main() {
  final bare = Dive(
    id: 'd1',
    diveNumber: 1,
    dateTime: DateTime(2026, 1, 1),
    maxDepth: 18,
  );

  late _CountingLocationService gps;

  /// The seed the new-site form was opened with, or 'unopened'.
  late Object? seeded;

  setUp(() {
    gps = _CountingLocationService();
    seeded = 'unopened';
  });

  Future<void> pumpPage(
    WidgetTester tester,
    Widget body, {
    List<Override> overrides = const [],
  }) async {
    final router = GoRouter(
      initialLocation: '/dive',
      routes: [
        GoRoute(
          path: '/dive',
          builder: (context, state) => Scaffold(body: body),
        ),
        GoRoute(
          path: '/sites/new',
          builder: (context, state) {
            seeded = state.extra;
            return const Scaffold(body: Text('new site form'));
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...await getBaseOverrides(),
          locationServiceProvider.overrideWithValue(gps),
          sitesProvider.overrideWith((ref) async => const []),
          siteCatalogueProvider.overrideWithValue(FakeSiteCatalogue()),
          siteAreaAnchorRepositoryProvider.overrideWithValue(_NoAnchors()),
          validatedCurrentDiverIdProvider.overrideWith((ref) async => 'me'),
          ...overrides,
        ],
        child: MaterialApp.router(
          routerConfig: router,
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  EditSession<Dive> sittingOn(Dive dive) {
    final session = EditSession<Dive>(dive);
    addTearDown(session.dispose);
    return session;
  }

  AppLocalizations l10nOf(WidgetTester tester) =>
      AppLocalizations.of(tester.element(find.byType(Scaffold).first));

  GeoPoint? pickerPoint(WidgetTester tester) =>
      tester.widget<SitePickerSheet>(find.byType(SitePickerSheet)).diveLocation;

  group('pickSiteForSitting', () {
    Widget opener(EditSession<Dive> session, GeoPoint? near) => Consumer(
      builder: (context, ref, _) => TextButton(
        onPressed: () => pickSiteForSitting(context, ref, session, near: near),
        child: const Text('open picker'),
      ),
    );

    testWidgets('a new site made from the picker starts at the given point', (
      tester,
    ) async {
      await pumpPage(tester, opener(sittingOn(bare), _photo));

      await tester.tap(find.text('open picker'));
      await tester.pumpAndSettle();
      expect(pickerPoint(tester), _photo);
      await tester.tap(
        find.text(l10nOf(tester).diveLog_sitePicker_addDiveSite),
      );
      await tester.pumpAndSettle();

      expect(seeded, const NewSiteSeed(location: _photo));
      expect(gps.asked, 0);
    });

    testWidgets('the dive\'s own GPS outranks the given point', (tester) async {
      const measured = GeoPoint(20.6, -87.1);
      await pumpPage(
        tester,
        opener(sittingOn(bare.copyWith(entryLocation: measured)), _photo),
      );

      await tester.tap(find.text('open picker'));
      await tester.pumpAndSettle();
      expect(pickerPoint(tester), measured);
      await tester.tap(
        find.text(l10nOf(tester).diveLog_sitePicker_addDiveSite),
      );
      await tester.pumpAndSettle();

      expect(seeded, const NewSiteSeed(location: measured));
    });
  });

  group('the site row', () {
    /// Overrides the dive's suggestion, counting how often it is worked out.
    Override suggestion(List<int> computed) =>
        siteSuggestionForDiveProvider('d1').overrideWith((ref) async {
          computed.add(1);
          return suggestionFor(FakeMatchingService());
        });

    /// Holds the suggestion open, as the suggestion card on the page does.
    Future<void> showCard(WidgetTester tester) async {
      final container = ProviderScope.containerOf(
        tester.element(find.byType(DiveSiteRow)),
      );
      final card = container.listen(
        siteSuggestionForDiveProvider('d1'),
        (previous, next) {},
      );
      addTearDown(card.close);
      await tester.pumpAndSettle();
    }

    testWidgets('opens the picker at the point the suggestion found', (
      tester,
    ) async {
      final computed = <int>[];
      await pumpPage(
        tester,
        DiveSiteRow(session: sittingOn(bare)),
        overrides: [suggestion(computed)],
      );
      await showCard(tester);

      await tester.tap(find.text(l10nOf(tester).diveLog_edit_row_addSite));
      await tester.pumpAndSettle();

      expect(pickerPoint(tester), _photo);
      expect(gps.asked, 0);
      expect(computed, hasLength(1));
    });

    testWidgets('works out no suggestion of its own when the page has none', (
      tester,
    ) async {
      final computed = <int>[];
      await pumpPage(
        tester,
        DiveSiteRow(session: sittingOn(bare)),
        overrides: [suggestion(computed)],
      );

      await tester.tap(find.text(l10nOf(tester).diveLog_edit_row_addSite));
      await tester.pumpAndSettle();

      expect(pickerPoint(tester), isNull);
      expect(computed, isEmpty);
    });

    testWidgets('leaves out a suggestion the sitting turned down', (
      tester,
    ) async {
      final session = sittingOn(bare);
      session.holdChange(
        siteSuggestionDismissKey,
        cardId: diveHeaderCardId,
        write: () async {},
      );
      await pumpPage(
        tester,
        DiveSiteRow(session: session),
        overrides: [suggestion([])],
      );
      await showCard(tester);

      await tester.tap(find.text(l10nOf(tester).diveLog_edit_row_addSite));
      await tester.pumpAndSettle();

      expect(pickerPoint(tester), isNull);
    });
  });
}
