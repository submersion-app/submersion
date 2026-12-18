// Sign in again tells Dropbox accounts apart by their account id, not their
// email: one address can hold a personal and a work account, and an address
// can change while the account stays the same.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/data/repositories/connected_accounts_repository.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/features/settings/presentation/widgets/accounts/account_sign_in.dart';
import 'package:submersion/features/settings/presentation/widgets/accounts/sign_in_again.dart';

import '../../../../../helpers/test_database.dart';
import '../../../../../support/sign_in_again_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final h = SignInHarness();

  setUp(h.setUp);
  tearDown(() => tearDownTestDatabase());

  Future<void> connect(WidgetTester tester) async {
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'the-code');
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();
  }

  testWidgets('another account behind the same email stops, named by its '
      'team', (tester) async {
    final group = accountGroup(
      kind: AccountKind.dropbox,
      identifier: 'diver@example.com',
      providerAccountId: 'dbid:personal',
    );
    final host = await h.pumpHost(
      tester,
      group: group,
      dropbox: fakeDropbox(
        email: 'diver@example.com',
        accountId: 'dbid:work',
        teamName: 'Reef Divers Ltd',
      ),
    );

    unawaited(signInAgain(host.$1, host.$2, group));
    await connect(tester);

    expect(find.text("That's a different account"), findsOneWidget);
    // Named once, by its team: not "uses diver@..., but you signed in as
    // diver@... (Reef Divers Ltd)", which repeats the address.
    expect(
      find.text(
        'diver@example.com (Reef Divers Ltd) is a different account from '
        'the one Submersion uses, even if its email address is the same.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Submersion uses diver@'), findsNothing);
    expect(h.sync.log, isEmpty);

    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
  });

  testWidgets('the personal account behind a work account\'s email is not '
      'named as the same address twice', (tester) async {
    final group = accountGroup(
      kind: AccountKind.dropbox,
      identifier: 'diver@example.com',
      providerAccountId: 'dbid:work',
    );
    final host = await h.pumpHost(
      tester,
      group: group,
      dropbox: fakeDropbox(
        email: 'diver@example.com',
        accountId: 'dbid:personal',
      ),
    );

    unawaited(signInAgain(host.$1, host.$2, group));
    await connect(tester);

    expect(find.text("That's a different account"), findsOneWidget);
    expect(
      find.text(
        'diver@example.com is a different account from the one Submersion '
        'uses, even if its email address is the same.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Submersion uses diver@'), findsNothing);

    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
  });

  testWidgets('an account on record by id alone names only the new one', (
    tester,
  ) async {
    final group = accountGroup(
      kind: AccountKind.dropbox,
      identifier: null,
      providerAccountId: 'dbid:personal',
    );
    final host = await h.pumpHost(
      tester,
      group: group,
      dropbox: fakeDropbox(accountId: 'dbid:other'),
    );

    unawaited(signInAgain(host.$1, host.$2, group));
    await connect(tester);

    expect(
      find.text(
        'other@example.com is a different account from the one Submersion '
        'uses, even if its email address is the same.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Submersion uses ,'), findsNothing);

    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
  });

  testWidgets('the same account signs in although its email changed', (
    tester,
  ) async {
    final group = accountGroup(
      kind: AccountKind.dropbox,
      identifier: 'diver@example.com',
      providerAccountId: 'dbid:personal',
    );
    final host = await h.pumpHost(
      tester,
      group: group,
      dropbox: fakeDropbox(
        email: 'new-address@example.com',
        accountId: 'dbid:personal',
      ),
    );

    final done = signInToGroup(
      host.$1,
      host.$2,
      group,
      expectedAccount: group.identifier,
      expectedAccountId: group.providerAccountId,
    );
    await connect(tester);

    expect(await done, isTrue);
    expect(find.text("That's a different account"), findsNothing);
  });

  // The account page's Sign in again, the account chooser and Set up Photos
  // call signInToGroup with no expectations: the account's own id still
  // decides, so another workspace behind the same email cannot take over its
  // connection, and the refusal is shown rather than dropped.
  testWidgets('a sign-in with no expectations still checks the account id', (
    tester,
  ) async {
    final group = accountGroup(
      kind: AccountKind.dropbox,
      identifier: 'diver@example.com',
      providerAccountId: 'dbid:personal',
    );
    final host = await h.pumpHost(
      tester,
      group: group,
      dropbox: fakeDropbox(
        email: 'diver@example.com',
        accountId: 'dbid:work',
        teamName: 'Reef Divers Ltd',
      ),
    );

    final done = signInToGroup(host.$1, host.$2, group);
    await connect(tester);

    expect(await done, isFalse);
    expect(
      find.text(
        'diver@example.com (Reef Divers Ltd) is a different account from '
        'the one Submersion uses, even if its email address is the same.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a caller that handles the refusal is not shown it twice', (
    tester,
  ) async {
    final group = accountGroup(
      kind: AccountKind.dropbox,
      identifier: 'diver@example.com',
      providerAccountId: 'dbid:personal',
    );
    final host = await h.pumpHost(
      tester,
      group: group,
      dropbox: fakeDropbox(email: 'diver@example.com', accountId: 'dbid:work'),
    );

    String? handed;
    final done = signInToGroup(
      host.$1,
      host.$2,
      group,
      onDifferentAccount: (account) => handed = account,
    );
    await connect(tester);

    expect(await done, isFalse);
    expect(handed, 'diver@example.com');
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('a sign-in records the account id on its row', (tester) async {
    final accounts = ConnectedAccountsRepository();
    await accounts.create(
      kind: AccountKind.dropbox,
      label: 'dropbox',
      id: 'dropbox',
    );
    // No email on record either, so the sign-in records both.
    final group = accountGroup(kind: AccountKind.dropbox, identifier: null);
    final host = await h.pumpHost(
      tester,
      group: group,
      dropbox: fakeDropbox(accountId: 'dbid:personal'),
    );

    final done = signInToGroup(host.$1, host.$2, group);
    await connect(tester);

    expect(await done, isTrue);
    final row = (await accounts.getById('dropbox'))!;
    expect(row.providerAccountId, 'dbid:personal');
    expect(row.accountIdentifier, 'other@example.com');
  });
}
