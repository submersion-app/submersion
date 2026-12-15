import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/nav_track/data/services/nav_track_import_service.dart';
import 'package:submersion/features/nav_track/presentation/providers/nav_track_import_flow_providers.dart';
import 'package:submersion/features/seacraft_enc/domain/enc_console_connector.dart';
import 'package:submersion/features/seacraft_enc/presentation/pages/enc_download_page.dart';
import 'package:submersion/features/transfer/presentation/widgets/nav_consoles_section_content.dart';

import '../../../../helpers/test_app.dart';
import '../../../seacraft_enc/domain/fake_enc_console.dart';

/// The ENC download page reads no stored routes before it connects.
class _NoImports extends Fake implements NavTrackImportService {}

void main() {
  testWidgets('names the section and offers the Seacraft ENC under it', (
    tester,
  ) async {
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          encConsoleConnectorProvider.overrideWithValue(
            FakeConnector(FakeConnection({}), state: EncBluetoothState.off),
          ),
          navTrackImportServiceProvider.overrideWithValue(_NoImports()),
        ],
        child: const NavConsolesSectionContent(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Navigation consoles'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('transfer-enc-download')),
        matching: find.text('Seacraft ENC'),
      ),
      findsOneWidget,
    );
    expect(
      find.text('Download underwater routes over Bluetooth'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('transfer-enc-download')));
    await tester.pumpAndSettle();

    expect(find.byType(EncDownloadPage), findsOneWidget);
    expect(find.textContaining('Bluetooth is off'), findsOneWidget);
  });
}
