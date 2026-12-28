import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';

import 'package:submersion/core/providers/google_web_client_id_provider.dart';
import 'package:submersion/core/services/cloud_storage/google_drive/google_web_client_id_store.dart';
import 'package:submersion/features/settings/presentation/widgets/google_web_client_id_dialog.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion_google_sign_in_web/deferred_google_sign_in.dart';

import '../../../../support/fake_keychain_storage.dart';

/// The dialog a browser shows before its first Google sign-in (issue
/// #4121): the client id of the user's own Google Cloud project, checked
/// for shape and kept in the browser. Opened again it changes the stored one
/// (issue #4167).
void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  const valid = '433819313354-abc123def.apps.googleusercontent.com';

  Future<
    ({
      Future<bool?> Function() result,
      InMemoryKeychain keychain,
      List<Uri> opened,
    })
  >
  pumpDialog(WidgetTester tester, {String? currentId}) async {
    final keychain = InMemoryKeychain();
    if (currentId != null) {
      keychain.values[GoogleWebClientIdStore.key] = currentId;
    }
    final opened = <Uri>[];
    Future<bool?>? result;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          googleWebClientIdStoreProvider.overrideWithValue(
            GoogleWebClientIdStore(storage: keychain),
          ),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () {
                  result = showDialog<bool>(
                    context: context,
                    builder: (_) => GoogleWebClientIdDialog(
                      currentId: currentId,
                      openUri: (uri) async {
                        opened.add(uri);
                        return true;
                      },
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return (result: () => result!, keychain: keychain, opened: opened);
  }

  /// Puts a browser's Google sign-in in place, counting how often it starts
  /// loading Google's script. The load fails, as a content blocker makes it.
  int Function() installBlockedGoogle() {
    final original = GoogleSignInPlatform.instance;
    addTearDown(() => GoogleSignInPlatform.instance = original);
    var loads = 0;
    GoogleSignInPlatform.instance = DeferredGoogleSignIn(
      create: () {
        loads++;
        throw StateError('blocked');
      },
    );
    return () => loads;
  }

  testWidgets("opening it starts loading Google's script, and a load that "
      'fails does not keep it from opening', (tester) async {
    final loads = installBlockedGoogle();
    await pumpDialog(tester);
    expect(loads(), 1);
    expect(tester.takeException(), isNull);
    expect(find.text(en.web_googleClientId_title), findsOneWidget);
  });

  testWidgets('says plainly that an id of your own cannot open the library '
      'the other apps sync', (tester) async {
    await pumpDialog(tester);
    expect(find.text(en.web_googleClientId_ownProjectNote), findsOneWidget);
  });

  testWidgets('an id of the wrong shape is refused with a message', (
    tester,
  ) async {
    final dialog = await pumpDialog(tester);
    await tester.enterText(find.byType(TextField), 'not an id');
    await tester.tap(find.text(en.common_action_save));
    await tester.pumpAndSettle();
    expect(find.text(en.web_googleClientId_invalid), findsOneWidget);
    expect(find.text(en.web_googleClientId_title), findsOneWidget);
    expect(dialog.keychain.values, isEmpty);
  });

  testWidgets('a valid id is stored, trimmed, and the dialog closes', (
    tester,
  ) async {
    final dialog = await pumpDialog(tester);
    await tester.enterText(find.byType(TextField), '  $valid ');
    await tester.tap(find.text(en.common_action_save));
    await tester.pumpAndSettle();
    expect(await dialog.result(), isTrue);
    expect(dialog.keychain.values[GoogleWebClientIdStore.key], valid);
    expect(find.text(en.web_googleClientId_title), findsNothing);
  });

  // With semantics on, the browser's own input can lose the focus an
  // autofocus gave it while the dialog opens, and then swallows what is
  // typed. No widget test runs that engine code, so these pin the switch.
  bool fieldFocused(WidgetTester tester) => tester
      .state<EditableTextState>(find.byType(EditableText))
      .widget
      .focusNode
      .hasFocus;

  testWidgets('the field takes the focus as the dialog opens', (tester) async {
    await pumpDialog(tester);
    expect(fieldFocused(tester), isTrue);
  }, semanticsEnabled: false);

  testWidgets('with a screen reader the field waits to be chosen', (
    tester,
  ) async {
    await pumpDialog(tester);
    expect(fieldFocused(tester), isFalse);

    await tester.enterText(find.byType(TextField), valid);
    expect(find.text(valid), findsOneWidget);
  });

  testWidgets('cancel stores nothing', (tester) async {
    final dialog = await pumpDialog(tester);
    await tester.enterText(find.byType(TextField), valid);
    await tester.tap(find.text(en.common_action_cancel));
    await tester.pumpAndSettle();
    expect(await dialog.result(), isNot(isTrue));
    expect(dialog.keychain.values, isEmpty);
  });

  group('changing a stored id (#4167)', () {
    const sameProject = '433819313354-other.apps.googleusercontent.com';
    const elsewhere = '999999999999-abc123def.apps.googleusercontent.com';
    final warning = find.text(en.web_googleClientId_otherProject);

    testWidgets('opens filled in', (tester) async {
      await pumpDialog(tester, currentId: valid);
      expect(find.widgetWithText(TextField, valid), findsOneWidget);
      expect(warning, findsNothing);
    });

    testWidgets('saving the same id just closes', (tester) async {
      final dialog = await pumpDialog(tester, currentId: valid);
      dialog.keychain.values.clear();
      await tester.tap(find.text(en.common_action_save));
      await tester.pumpAndSettle();
      expect(await dialog.result(), isFalse);
      expect(dialog.keychain.values, isEmpty);
    });

    testWidgets('an id from another project warns before it is saved', (
      tester,
    ) async {
      final dialog = await pumpDialog(tester, currentId: valid);
      await tester.enterText(find.byType(TextField), elsewhere);
      await tester.pump();
      expect(warning, findsOneWidget);
      // It appears while the user types, so a screen reader is told.
      expect(
        tester.getSemantics(warning),
        matchesSemantics(
          label: en.web_googleClientId_otherProject,
          isLiveRegion: true,
        ),
      );
      await tester.enterText(find.byType(TextField), sameProject);
      await tester.pump();
      expect(warning, findsNothing);
      await tester.enterText(find.byType(TextField), elsewhere);
      await tester.tap(find.text(en.common_action_save));
      await tester.pumpAndSettle();
      expect(await dialog.result(), isTrue);
      expect(dialog.keychain.values[GoogleWebClientIdStore.key], elsewhere);
    });

    testWidgets('a first id has no other project to warn about', (
      tester,
    ) async {
      await pumpDialog(tester);
      await tester.enterText(find.byType(TextField), elsewhere);
      await tester.pump();
      expect(warning, findsNothing);
    });

    testWidgets('fits a small phone with a long id and the warning', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(360, 560));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await pumpDialog(tester, currentId: valid);
      await tester.enterText(
        find.byType(TextField),
        '999999999999-${'a' * 32}.apps.googleusercontent.com',
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(warning, findsOneWidget);
      expect(find.text(en.common_action_save).hitTestable(), findsOneWidget);
    });
  });

  testWidgets('the help link opens the web guide\'s Google Drive section', (
    tester,
  ) async {
    final dialog = await pumpDialog(tester);
    await tester.tap(find.text(en.web_googleClientId_help));
    await tester.pumpAndSettle();
    expect(dialog.opened.single.toString(), contains('web-app'));
    expect(dialog.opened.single.fragment, 'google-drive');
  });
}
