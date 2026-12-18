// Sign in again tells Dropbox accounts apart by their account id, not their
// email: one address can hold a personal and a work account, and an address
// can change while the account stays the same.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/data/repositories/connected_accounts_repository.dart';
import 'package:submersion/core/services/accounts/account_identity.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/features/settings/presentation/providers/account_group_providers.dart';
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
  // connection, and the refusal is shown rather than dropped: in a dialog,
  // which a sheet the sign-in started from cannot cover as it does a snack
  // bar.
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

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text("That's a different account"), findsOneWidget);
    expect(
      find.text(
        'diver@example.com (Reef Divers Ltd) is a different account from '
        'the one Submersion uses, even if its email address is the same.',
      ),
      findsOneWidget,
    );
    expect(find.byType(SnackBar), findsNothing);

    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(await done, isFalse);
    expect(find.byType(AlertDialog), findsNothing);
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
    expect(find.byType(AlertDialog), findsNothing);
  });

  // "Add an account" reuses the one Dropbox row (its id is fixed), so adding
  // Dropbox again is a sign-in to that account and is checked the same way.
  group('Add an account > Dropbox', () {
    final rowId = accountIdFor(
      kind: AccountKind.dropbox,
      naturalKey: naturalKeyForKind(AccountKind.dropbox)!,
    );

    Future<ConnectedAccountsRepository> existingRow(String? accountId) async {
      final accounts = ConnectedAccountsRepository();
      await accounts.create(
        kind: AccountKind.dropbox,
        label: 'Dropbox',
        id: rowId,
        accountIdentifier: 'diver@example.com',
      );
      if (accountId != null) {
        await accounts.setProviderAccountId(rowId, accountId);
      }
      return accounts;
    }

    testWidgets('another account behind the same email is refused', (
      tester,
    ) async {
      final accounts = await existingRow('dbid:personal');
      final host = await h.pumpHost(
        tester,
        dropbox: fakeDropbox(
          email: 'diver@example.com',
          accountId: 'dbid:work',
          teamName: 'Reef Divers Ltd',
        ),
      );

      final added = addAccountRow(host.$1, host.$2, AccountKindOffer.dropbox);
      await connect(tester);

      expect(
        find.text(
          'diver@example.com (Reef Divers Ltd) is a different account from '
          'the one Submersion uses, even if its email address is the same.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      expect(await added, isNull);
      expect(
        (await accounts.getById(rowId))!.providerAccountId,
        'dbid:personal',
      );
    });

    testWidgets('the same account is added again', (tester) async {
      final accounts = await existingRow('dbid:personal');
      final host = await h.pumpHost(
        tester,
        dropbox: fakeDropbox(
          email: 'diver@example.com',
          accountId: 'dbid:personal',
        ),
      );

      final added = addAccountRow(host.$1, host.$2, AccountKindOffer.dropbox);
      await connect(tester);

      expect((await added)?.id, rowId);
      expect(find.text("That's a different account"), findsNothing);
      expect(
        (await accounts.getById(rowId))!.providerAccountId,
        'dbid:personal',
      );
    });

    // A row whose id was never recorded (its old token already refused)
    // still names an email: that is checked instead.
    testWidgets('a row with an email and no id refuses another email', (
      tester,
    ) async {
      final accounts = await existingRow(null);
      final host = await h.pumpHost(
        tester,
        dropbox: fakeDropbox(
          email: 'someone@example.com',
          accountId: 'dbid:someone',
        ),
      );

      final added = addAccountRow(host.$1, host.$2, AccountKindOffer.dropbox);
      await connect(tester);

      expect(
        find.text(
          'Submersion uses diver@example.com, but you signed in as '
          'someone@example.com.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      expect(await added, isNull);
      final row = (await accounts.getById(rowId))!;
      expect(row.providerAccountId, isNull);
      expect(row.accountIdentifier, 'diver@example.com');
    });

    testWidgets('a first Dropbox account takes any account', (tester) async {
      final host = await h.pumpHost(
        tester,
        dropbox: fakeDropbox(accountId: 'dbid:work'),
      );

      final added = addAccountRow(host.$1, host.$2, AccountKindOffer.dropbox);
      await connect(tester);

      expect((await added)?.id, rowId);
      expect(
        (await ConnectedAccountsRepository().getById(rowId))!.providerAccountId,
        'dbid:work',
      );
    });
  });

  testWidgets('a sign-in with no expectations falls back to the email '
      'where no id is on record', (tester) async {
    final group = accountGroup(
      kind: AccountKind.dropbox,
      identifier: 'diver@example.com',
    );
    final host = await h.pumpHost(
      tester,
      group: group,
      dropbox: fakeDropbox(
        email: 'someone@example.com',
        accountId: 'dbid:someone',
      ),
    );

    final done = signInToGroup(host.$1, host.$2, group);
    await connect(tester);

    expect(
      find.text(
        'Submersion uses diver@example.com, but you signed in as '
        'someone@example.com.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(await done, isFalse);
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
