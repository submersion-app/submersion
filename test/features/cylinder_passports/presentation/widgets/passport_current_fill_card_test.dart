import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/cylinder_passports/data/repositories/cylinder_fill_repository.dart';
import 'package:submersion/features/cylinder_passports/data/services/nfc_tag_service.dart';
import 'package:submersion/features/cylinder_passports/domain/entities/cylinder_fill.dart';
import 'package:submersion/features/cylinder_passports/presentation/providers/cylinder_passport_providers.dart';
import 'package:submersion/features/cylinder_passports/presentation/widgets/passport_current_fill_card.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/fake_nfc.dart';
import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../../helpers/test_database.dart';

void main() {
  const id = 'eq-1';
  const pid = '8f3a5c1e-1b2c-4d5e-8f90-1234567890ab';
  const tank = EquipmentItem(
    id: id,
    name: 'Faber 12',
    type: EquipmentType.tank,
  );

  setUp(() async {
    await setUpTestDatabase();
  });
  tearDown(tearDownTestDatabase);

  /// Logs a 32 percent fill through the card's own Log a fill sheet.
  Future<AppLocalizations> logFill(
    WidgetTester tester, {
    required NfcSupport support,
  }) async {
    final overrides = await getBaseOverrides(
      nfcTagService: FakeNfcTagService(
        supportValue: support,
        waitForCancel: true,
      ),
    );
    await tester.pumpWidget(
      testApp(
        overrides: [
          ...overrides,
          cylinderFillRepositoryProvider.overrideWithValue(_CapturingRepo()),
          equipmentItemProvider(id).overrideWith((ref) async => tank),
          passportIdProvider(id).overrideWith((ref) async => pid),
          serviceClockStatusesProvider(
            id,
          ).overrideWith((ref) async => const []),
          serviceRecordsForEquipmentProvider(
            id,
          ).overrideWith((ref) async => const []),
        ],
        child: const SingleChildScrollView(
          child: PassportCurrentFillCard(equipmentId: id, passportId: pid),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(PassportCurrentFillCard)),
    );
    await tester.tap(find.text(l10n.passport_fill_log));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('logFill_o2')), '32');
    await tester.ensureVisible(find.text(l10n.forms_save));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.forms_save));
    await tester.pumpAndSettle();
    return l10n;
  }

  testWidgets('saving a fill with NFC on offers to write it to the tag', (
    tester,
  ) async {
    final l10n = await logFill(tester, support: NfcSupport.enabled);
    expect(find.text(l10n.passport_fill_writeToTagTitle), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.textContaining('EAN32'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('saving a fill with NFC off offers nothing', (tester) async {
    final l10n = await logFill(tester, support: NfcSupport.disabled);
    expect(find.text(l10n.passport_fill_writeToTagTitle), findsNothing);
  });

  /// Shows the card for one stored [newest] fill, in [locale] and with the
  /// diver's ppO2 limits.
  Future<AppLocalizations> showFill(
    WidgetTester tester, {
    required CylinderFill newest,
    Locale locale = const Locale('en'),
    double ppO2Working = 1.4,
    double ppO2Deco = 1.6,
  }) async {
    final overrides = await getBaseOverrides(
      settingsNotifier: MockSettingsNotifier(
        AppSettings(ppO2MaxWorking: ppO2Working, ppO2MaxDeco: ppO2Deco),
      ),
    );
    await tester.pumpWidget(
      testApp(
        locale: locale,
        overrides: [
          ...overrides,
          newestFillProvider(id).overrideWith((ref) async => newest),
        ],
        child: const SingleChildScrollView(
          child: PassportCurrentFillCard(equipmentId: id, passportId: null),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return AppLocalizations.of(
      tester.element(find.byType(PassportCurrentFillCard)),
    );
  }

  CylinderFill storedFill({double o2 = 21}) => CylinderFill(
    id: 'f-1',
    passportId: pid,
    equipmentId: id,
    filledAt: DateTime(2026, 12, 14),
    o2Percent: o2,
    pressureBar: 218,
    createdAt: DateTime(2026, 12, 14),
    updatedAt: DateTime(2026, 12, 14),
  );

  testWidgets('an air fill reads in the app language (issue #5744)', (
    tester,
  ) async {
    await showFill(tester, newest: storedFill(), locale: const Locale('de'));
    expect(find.text('Luft'), findsOneWidget);
    expect(find.text('Air'), findsNothing);
  });

  testWidgets('a nitrox fill keeps its designation in every language', (
    tester,
  ) async {
    await showFill(
      tester,
      newest: storedFill(o2: 32),
      locale: const Locale('de'),
    );
    expect(find.text('EAN32'), findsOneWidget);
  });

  testWidgets('one MOD line when the working and deco limits match', (
    tester,
  ) async {
    await showFill(
      tester,
      newest: storedFill(),
      ppO2Working: 1.6,
      ppO2Deco: 1.6,
    );
    expect(find.textContaining('MOD'), findsOneWidget);
  });

  testWidgets('one MOD line when the limits differ only by float noise', (
    tester,
  ) async {
    await showFill(
      tester,
      newest: storedFill(),
      ppO2Working: 1.6,
      ppO2Deco: 1.6 + 1e-12,
    );
    expect(find.textContaining('MOD'), findsOneWidget);
  });

  testWidgets('a MOD line for each limit when they differ', (tester) async {
    await showFill(tester, newest: storedFill());
    expect(find.textContaining('MOD'), findsNWidgets(2));
  });
}

/// Holds the fills it saves, so the newest fill is the one just logged.
class _CapturingRepo extends CylinderFillRepository {
  final saved = <CylinderFill>[];

  @override
  Future<CylinderFill> create(CylinderFill fill) async {
    saved.add(fill);
    return fill;
  }

  @override
  Future<List<CylinderFill>> getForCylinder({
    required String? passportId,
    required String equipmentId,
  }) async => saved.reversed.toList();
}
