import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/shared/widgets/entity_list_item/entity_list_item_style.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/certification_agencies/presentation/widgets/agency_logo_tile.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/certifications/presentation/widgets/certification_list_content.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/test_app.dart';

/// The tile watches [settingsProvider]; the real notifier reaches for the
/// database, so stand in with a fixed [AppSettings].
class _TestSettingsNotifier extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _TestSettingsNotifier() : super(const AppSettings());

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Certification _certification(String agency) => Certification(
  id: 'cert-1',
  diverId: 'diver-1',
  name: '',
  agency: agency,
  level: CertificationLevel.openWater.name,
  issueDate: DateTime(2023, 6, 15),
  createdAt: DateTime(2023, 6, 15),
  updatedAt: DateTime(2023, 6, 15),
);

/// The list tile leads with the agency's logo (issue #5349).
void main() {
  Future<void> pump(WidgetTester tester, Certification certification) async {
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          settingsProvider.overrideWith((ref) => _TestSettingsNotifier()),
        ],
        child: CertificationListTile(certification: certification),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a built-in agency leads with its logo', (tester) async {
    await pump(tester, _certification(CertificationAgency.padi.name));

    final tile = tester.widget<AgencyLogoTile>(find.byType(AgencyLogoTile));
    expect(tile.agency.id, 'padi');
    expect(
      tester.getSize(find.byType(AgencyLogoTile)),
      const Size.square(EntityListItemStyle.detailedLeadingSize),
    );
    expect(
      tester.widget<Image>(find.byType(Image)).image,
      const AssetImage('assets/certification_agencies/padi.png'),
    );
  });

  testWidgets('an agency with no logo keeps the badge', (tester) async {
    await pump(tester, _certification(CertificationAgency.other.name));

    expect(find.byType(Image), findsNothing);
    expect(find.text('Othe'), findsOneWidget);
  });
}
