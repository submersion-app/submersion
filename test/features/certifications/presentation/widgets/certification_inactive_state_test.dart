import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/certifications/presentation/pages/certification_detail_page.dart';
import 'package:submersion/features/certifications/presentation/providers/certification_providers.dart';
import 'package:submersion/features/certifications/presentation/widgets/certification_list_content.dart';
import 'package:submersion/features/courses/presentation/providers/course_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

/// The tile watches [settingsProvider]; the real notifier reaches for the
/// database, so stand in with a fixed [AppSettings].
class _TestSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _TestSettingsNotifier() : super(const AppSettings());

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Certification _card(
  String id, {
  bool archived = false,
  DateTime? issued,
  DateTime? expiry,
}) => Certification(
  id: id,
  diverId: 'diver-1',
  name: '',
  agency: CertificationAgency.cmas.name,
  level: CertificationLevel.cmas1StarDiver.name,
  issueDate: issued,
  expiryDate: expiry,
  isArchived: archived,
  createdAt: DateTime(2020),
  updatedAt: DateTime(2020),
);

/// Archived and superseded certifications no longer warn (issue #5601).
void main() {
  group('CertificationListTile', () {
    Future<void> pump(
      WidgetTester tester,
      Certification certification, {
      Map<String, Certification> superseding = const {},
    }) async {
      await tester.pumpWidget(
        testApp(
          locale: const Locale('en'),
          overrides: [
            settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
            certificationSupersessionProvider.overrideWithValue(superseding),
          ],
          child: CertificationListTile(certification: certification),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('an expired card warns', (tester) async {
      await pump(tester, _card('c1', expiry: DateTime(2021)));
      expect(find.text('Expired'), findsOneWidget);
    });

    testWidgets('an archived expired card says Archived, not Expired', (
      tester,
    ) async {
      await pump(tester, _card('c1', archived: true, expiry: DateTime(2021)));
      expect(find.text('Archived'), findsOneWidget);
      expect(find.text('Expired'), findsNothing);
    });

    testWidgets('a superseded expired card says Superseded', (tester) async {
      final renewal = _card('c2', issued: DateTime(2025));
      await pump(
        tester,
        _card('c1', issued: DateTime(2024), expiry: DateTime(2025)),
        superseding: {'c1': renewal},
      );
      expect(find.text('Superseded'), findsOneWidget);
      expect(find.text('Expired'), findsNothing);
    });
  });

  group('CertificationDetailPage banner and menu', () {
    Future<void> pump(
      WidgetTester tester,
      Certification certification, {
      Map<String, Certification> superseding = const {},
    }) async {
      final overrides = await getBaseOverrides();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...overrides,
            certificationByIdProvider(
              certification.id,
            ).overrideWith((ref) async => certification),
            courseForCertificationProvider(
              certification.id,
            ).overrideWith((ref) async => null),
            certificationSupersessionProvider.overrideWithValue(superseding),
          ].cast(),
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: CertificationDetailPage(
              certificationId: certification.id,
              embedded: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('an archived card shows a neutral banner and offers Restore', (
      tester,
    ) async {
      await pump(tester, _card('c1', archived: true, expiry: DateTime(2021)));

      expect(find.text('Archived'), findsOneWidget);
      expect(
        find.text('Kept as a record. It no longer warns or counts.'),
        findsOneWidget,
      );
      expect(find.text('This certification has expired'), findsNothing);

      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      expect(find.text('Restore'), findsOneWidget);
      expect(find.text('Archive'), findsNothing);
    });

    testWidgets('a superseded card names the card that replaced it', (
      tester,
    ) async {
      final renewal = _card('c2', issued: DateTime(2025, 3, 1));
      await pump(
        tester,
        _card('c1', issued: DateTime(2024), expiry: DateTime(2025)),
        superseding: {'c1': renewal},
      );

      expect(find.text('Superseded'), findsOneWidget);
      expect(
        find.textContaining('Replaced by the card issued on'),
        findsOneWidget,
      );
      expect(find.text('This certification has expired'), findsNothing);
    });

    testWidgets('an active card offers Archive', (tester) async {
      await pump(tester, _card('c1', expiry: DateTime(2021)));

      expect(find.text('This certification has expired'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();
      expect(find.text('Archive'), findsOneWidget);
    });
  });
}
