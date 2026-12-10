import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:submersion/features/media/data/immich/immich_settings.dart';
import 'package:submersion/features/media/presentation/pages/immich_settings_page.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/features/media/presentation/providers/url_tab_providers.dart';

import '../../../../helpers/test_app.dart';
import '../../../../support/fake_keychain_storage.dart';

void main() {
  late InMemoryKeychain keychain;
  setUp(() => keychain = InMemoryKeychain());

  Future<void> pumpPage(WidgetTester tester, http.Client client) async {
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: [
          immichSettingsStoreProvider.overrideWithValue(
            ImmichSettingsStore(storage: keychain),
          ),
          httpClientProvider.overrideWithValue(client),
        ],
        child: const ImmichSettingsPage(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextField, label);
  Finder save() => find.widgetWithText(FilledButton, 'Test and save');
  bool saveEnabled(WidgetTester tester) =>
      tester.widget<FilledButton>(save()).onPressed != null;

  Future<ImmichSettings?> stored() =>
      ImmichSettingsStore(storage: keychain).load();

  testWidgets('minutes outside 0 to 720 turn Save off', (tester) async {
    await pumpPage(tester, MockClient((_) async => http.Response('', 404)));

    for (final (text, valid) in [
      ('721', false),
      ('-5', false),
      ('ten', false),
      ('0', true),
      ('720', true),
    ]) {
      await tester.enterText(field('Minutes before the dive'), text);
      await tester.pump();
      expect(saveEnabled(tester), valid, reason: text);
      expect(
        find.text('Enter 0 to 720'),
        valid ? findsNothing : findsOneWidget,
      );
    }
  });

  testWidgets('warns about plain http only', (tester) async {
    await pumpPage(tester, MockClient((_) async => http.Response('', 404)));
    const warning = 'Without https, the API key travels unencrypted';

    await tester.enterText(field('Server address'), 'http://192.168.1.5:2283');
    await tester.pump();
    expect(find.text(warning), findsOneWidget);

    await tester.enterText(field('Server address'), 'photos.example.com');
    await tester.pump();
    expect(find.text(warning), findsNothing);
  });

  testWidgets('a refused key is shown and nothing is saved', (tester) async {
    await pumpPage(tester, MockClient((_) async => http.Response('', 401)));
    await tester.enterText(field('Server address'), 'photos.example.com');
    await tester.enterText(field('API key'), 'REPLACE_ME');

    await tester.tap(save());
    await tester.pumpAndSettle();

    expect(find.textContaining('did not accept the API key'), findsOneWidget);
    expect(await stored(), isNull);
  });

  testWidgets('an address that is not a URL is shown, not thrown', (
    tester,
  ) async {
    await pumpPage(tester, MockClient((_) async => http.Response('', 404)));
    await tester.enterText(field('Server address'), 'http://[');

    await tester.tap(save());
    await tester.pumpAndSettle();

    expect(
      find.text('The address does not answer like an Immich server'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a working key saves the cleaned address and names the user', (
    tester,
  ) async {
    final requests = <Uri>[];
    await pumpPage(
      tester,
      MockClient((request) async {
        requests.add(request.url);
        return http.Response(
          '{"name": "Sam", "email": "sam@example.com"}',
          200,
        );
      }),
    );
    await tester.enterText(
      field('Server address'),
      ' photos.example.com/api/ ',
    );
    await tester.enterText(field('API key'), ' REPLACE_ME ');
    await tester.enterText(field('Minutes after the dive'), '90');
    await tester.pump();
    expect(
      find.descendant(
        of: field('Minutes after the dive'),
        matching: find.text('90'),
      ),
      findsOneWidget,
    );

    await tester.ensureVisible(save());
    await tester.tap(save());
    await tester.pumpAndSettle();

    expect(
      requests.single.toString(),
      'https://photos.example.com/api/users/me',
    );
    expect(find.text('Connected to Immich as Sam'), findsOneWidget);
    final settings = await stored();
    expect(settings?.serverUrl, 'https://photos.example.com');
    expect(settings?.apiKey, 'REPLACE_ME');
    expect(settings?.minutesAfter, 90);
    expect(find.text('Disconnect'), findsOneWidget);
  });
}
