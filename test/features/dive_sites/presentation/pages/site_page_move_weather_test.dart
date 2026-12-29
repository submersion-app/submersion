import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/editing/site_plain_fields.dart';
import 'package:submersion/features/rules/data/services/rule_engine.dart';
import 'package:submersion/features/rules/domain/entities/rule_run.dart';
import 'package:submersion/features/rules/domain/rule_subject.dart';
import 'package:submersion/features/rules/presentation/providers/rule_providers.dart';
import 'package:submersion/features/weather/data/services/site_weather_service.dart';
import 'package:submersion/features/weather/presentation/providers/weather_providers.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/shared/widgets/record_editing/record_card_frame.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_controller.dart';

import 'site_detail_page_unlock_harness.dart';

class _Service extends Fake implements SiteWeatherService {
  final asked = <(String, String?)>[];

  @override
  Future<List<SiteWeatherDive>> divesAt(
    String siteId, {
    String? diverId,
  }) async {
    asked.add((siteId, diverId));
    return const [
      (
        id: 'd1',
        hasOwnFix: false,
        hasGap: true,
        isFetched: false,
        weather: (
          windSpeed: null,
          windDirection: null,
          cloudCover: null,
          precipitation: null,
          humidity: null,
          weatherCode: null,
          weatherConditions: null,
        ),
      ),
    ];
  }
}

/// No rules, so none of their messages comes before the offer.
class _NoRules extends Fake implements RuleEngine {
  @override
  Future<Map<String, Set<String>>?> matchesBeforeEdit({
    required String diverId,
    required RuleSubject subject,
    required Set<String> ids,
  }) async => const {};

  @override
  Future<RuleRunResult> run(RuleRunRequest request) async =>
      RuleRunResult.noRules;
}

/// Issue #6273: saving a site from its page follows up on its coordinates.
void main() {
  final l = AppLocalizationsEn();

  // A site with coordinates shows its map, whose loading never settles here.
  Future<void> frames(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<_Service> saveAfter(
    WidgetTester tester,
    void Function(EditSession<DiveSite> session) change, {
    Object? failWith,
  }) async {
    final service = _Service();
    final page = await pumpSitePage(
      tester,
      extra: [
        siteWeatherServiceProvider.overrideWithValue(service),
        ruleEngineProvider.overrideWithValue(_NoRules()),
      ],
    );
    page.save.failWith = failWith;
    await tester.tap(find.byIcon(Icons.lock_outline));
    await tester.pumpAndSettle();
    change(
      RecordEditScope.maybeOf<DiveSite>(
        tester.element(find.byType(RecordCardFrame<DiveSite>).first),
      )!.session!,
    );
    await frames(tester);
    await tester.tap(find.text(l.forms_save));
    await frames(tester);
    return service;
  }

  testWidgets('new coordinates offer the weather once saved', (tester) async {
    final service = await saveAfter(
      tester,
      (session) => session.set(siteLocationField, const GeoPoint(46.5, 7.5)),
    );
    expect(service.asked, [('s1', 'me')]);
    expect(find.text(l.importSummary_conditionsMissing(1)), findsOneWidget);
    // The save is not held up: the page is locked again.
    expect(find.byIcon(Icons.lock_outline), findsOneWidget);
  });

  testWidgets('another change asks nothing', (tester) async {
    final service = await saveAfter(
      tester,
      (session) => session.set(siteNameField, 'Blue Hole North'),
    );
    expect(service.asked, isEmpty);
  });

  testWidgets('a save that failed asks nothing', (tester) async {
    final service = await saveAfter(
      tester,
      (session) => session.set(siteLocationField, const GeoPoint(46.5, 7.5)),
      failWith: StateError('locked'),
    );
    expect(service.asked, isEmpty);
  });
}
