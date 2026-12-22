import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dashboard/presentation/providers/gauge_providers.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_status_lights.dart';
import 'package:submersion/features/documents/domain/document_expiry.dart';
import 'package:submersion/features/documents/domain/entities/document.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

import '../../../../helpers/mock_providers.dart';

/// The home Medical light (issues #2253, #4994): the diver's own current
/// medical clearance, by its expiry state, one tap from the home page.
final _l10n = AppLocalizationsEn();

DateTime _today() {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
}

Document _clearance({
  String id = 'mc',
  int? expiresInDays,
  DocumentOwner owner = const DocumentOwner.personal(),
}) => Document(
  id: id,
  diverId: 'd1',
  owner: owner,
  type: DocumentType.medicalClearance,
  expiryDate: expiresInDays == null
      ? null
      : _today().add(Duration(days: expiresInDays)),
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

DashboardGauges _gauges({
  Document? medical,
  List<Document> attention = const [],
}) => DashboardGauges(
  hasGear: true,
  insurance: null,
  noFlyStatus: null,
  daysSinceLastDive: null,
  medicalClearance: medical,
  attentionDocuments: [
    for (final d in attention) (d, documentExpiryStatus(d, DateTime.now())),
  ],
);

class _Built {
  late List<HomeStatusLight> lights;
  late UnitFormatter units;
  String? pushed;

  HomeStatusLight? get medical =>
      lights.where((l) => l.type == HomeChipType.medical).firstOrNull;

  HomeStatusLight? get documents =>
      lights.where((l) => l.type == HomeChipType.documents).firstOrNull;
}

Future<_Built> _build(
  WidgetTester tester,
  DashboardGauges gauges, {
  Set<String> hidden = const {},
}) async {
  final built = _Built();
  final overrides = await getBaseOverrides();
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => Consumer(
          builder: (context, ref, _) {
            built.lights = buildHomeStatusLights(context, ref, gauges, hidden);
            built.units = ref.watch(unitFormatterProvider);
            return const Scaffold();
          },
        ),
      ),
      GoRoute(
        path: '/documents/:id',
        builder: (_, state) {
          built.pushed = '/documents/${state.pathParameters['id']}';
          return const Scaffold();
        },
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides.cast(),
      child: MaterialApp.router(
        routerConfig: router,
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return built;
}

void main() {
  testWidgets('no clearance, no light', (tester) async {
    final b = await _build(tester, _gauges());
    expect(b.medical, isNull);
  });

  testWidgets('a valid clearance is green and names its expiry', (
    tester,
  ) async {
    final doc = _clearance(expiresInDays: 400);
    final b = await _build(tester, _gauges(medical: doc));
    expect(b.medical!.tone, HomeLightTone.ok);
    expect(
      b.medical!.label,
      _l10n.dashboard_gauges_medicalOk(b.units.formatDate(doc.expiryDate)),
    );
    expect(b.medical!.icon, Icons.medical_information_outlined);
    expect(b.medical!.safety, isFalse);
  });

  testWidgets('inside its reminder lead it turns amber', (tester) async {
    final doc = _clearance(expiresInDays: 10);
    final b = await _build(tester, _gauges(medical: doc));
    expect(b.medical!.tone, HomeLightTone.warn);
    expect(
      b.medical!.label,
      _l10n.dashboard_gauges_medicalExpires(b.units.formatDate(doc.expiryDate)),
    );
  });

  testWidgets('the expiry day itself is amber, not red', (tester) async {
    final b = await _build(
      tester,
      _gauges(medical: _clearance(expiresInDays: 0)),
    );
    expect(b.medical!.tone, HomeLightTone.warn);
  });

  testWidgets('an expired clearance is red and a safety light', (tester) async {
    final b = await _build(
      tester,
      _gauges(medical: _clearance(expiresInDays: -1)),
    );
    expect(b.medical!.tone, HomeLightTone.alert);
    expect(b.medical!.safety, isTrue);
    expect(b.medical!.label, _l10n.dashboard_gauges_medicalExpired);
  });

  testWidgets('an undated clearance is on file', (tester) async {
    final b = await _build(tester, _gauges(medical: _clearance()));
    expect(b.medical!.tone, HomeLightTone.ok);
    expect(b.medical!.label, _l10n.dashboard_gauges_medicalOnFile);
  });

  testWidgets('hidden: only the expired light survives', (tester) async {
    const hidden = {'medical'};
    for (final days in [null, 400, 10]) {
      final b = await _build(
        tester,
        _gauges(medical: _clearance(expiresInDays: days)),
        hidden: hidden,
      );
      expect(b.medical, isNull, reason: 'expires in $days');
    }
    final b = await _build(
      tester,
      _gauges(medical: _clearance(expiresInDays: -1)),
      hidden: hidden,
    );
    expect(b.medical!.safety, isTrue);
  });

  testWidgets('tapping opens the clearance', (tester) async {
    final b = await _build(
      tester,
      _gauges(medical: _clearance(id: 'mc-7', expiresInDays: 400)),
    );
    b.medical!.onTap();
    await tester.pumpAndSettle();
    expect(b.pushed, '/documents/mc-7');
  });

  testWidgets("the diver's own clearances leave the Documents light", (
    tester,
  ) async {
    final own = _clearance(expiresInDays: -1);
    var b = await _build(tester, _gauges(medical: own, attention: [own]));
    expect(b.documents, isNull);
    expect(b.medical!.tone, HomeLightTone.alert);

    // One filed under a trip is still the diver's own.
    final onTrip = _clearance(
      id: 'trip',
      expiresInDays: 5,
      owner: const DocumentOwner(DocumentOwnerKind.trip, 't1'),
    );
    b = await _build(tester, _gauges(medical: onTrip, attention: [onTrip]));
    expect(b.documents, isNull);
  });

  testWidgets('without the medical feed, the Documents light still warns', (
    tester,
  ) async {
    // The clearance feed is loading or failed: the documents chip keeps the
    // diver's own expired clearance so the lapse is never silenced.
    final own = _clearance(expiresInDays: -1);
    final b = await _build(tester, _gauges(attention: [own]));
    expect(b.medical, isNull);
    expect(b.documents!.tone, HomeLightTone.alert);
  });

  testWidgets('without the medical feed, a hidden Documents light still '
      'shows the expired clearance', (tester) async {
    final own = _clearance(expiresInDays: -1);
    final b = await _build(
      tester,
      _gauges(attention: [own]),
      hidden: {'documents'},
    );
    expect(b.medical, isNull);
    expect(b.documents!.tone, HomeLightTone.alert);
    expect(b.documents!.safety, isTrue);
  });

  testWidgets("a buddy's clearance stays in the Documents light", (
    tester,
  ) async {
    final theirs = _clearance(
      id: 'buddy',
      expiresInDays: -1,
      owner: const DocumentOwner(DocumentOwnerKind.buddy, 'b1'),
    );
    final b = await _build(tester, _gauges(attention: [theirs]));
    expect(b.medical, isNull);
    expect(b.documents, isNotNull);
    expect(b.documents!.tone, HomeLightTone.alert);
  });
}
