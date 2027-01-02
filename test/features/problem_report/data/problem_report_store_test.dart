import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/problem_report/data/problem_report_store.dart';
import 'package:submersion/features/problem_report/domain/problem_report_draft.dart';
import 'package:submersion/features/problem_report/domain/sent_report.dart';

void main() {
  late Directory root;
  late File file;

  setUp(() {
    root = Directory.systemTemp.createTempSync('problem_report_store');
    addTearDown(() => root.deleteSync(recursive: true));
    file = File(p.join(root.path, 'problem_report', 'reports.json'));
  });

  ProblemReportStore open() => ProblemReportStore(directory: root.path);

  final sent = SentReport(
    reportId: '1a2b3c4d-5e6f-4a7b-8c9d-0e1f2a3b4c5d',
    token: 'secret',
    title: 'Chart is empty',
    issueNumber: 6071,
    issueUrl: Uri.parse(
      'https://github.com/submersion-app/submersion/issues/6071',
    ),
    sentAt: DateTime.utc(2026, 12, 22, 9, 30),
    state: SentReportState.closed,
    isComment: true,
  );

  test('keeps the draft and the sent reports across a restart', () async {
    final store = open();
    final draft = ProblemReportDraft.create().copyWith(title: 'Half written');
    final first = await store.load();

    await store.save(first.withDraft(draft).copyWith(sent: [sent]));
    final back = await open().load();

    expect(back.draft?.toJson(), draft.toJson());
    expect(back.sent.single.toJson(), sent.toJson());
    expect(back.sent.single.sentAt.isUtc, isTrue);
    expect(back.sent.single.state, SentReportState.closed);
  });

  test('the installation ID is random and then stays the same', () async {
    final first = await open().load();
    final again = await open().load();

    expect(first.installationId, matches(RegExp(r'^[0-9a-f-]{36}$')));
    expect(again.installationId, first.installationId);
  });

  test('withDraft(null) forgets the draft', () async {
    final store = open();
    final data = await store.load();
    await store.save(data.withDraft(ProblemReportDraft.create()));

    await store.save(data.withDraft(null));

    expect((await open().load()).draft, isNull);
  });

  test('keeps its folder out of device backups', () async {
    final excluded = <String>[];
    final store = ProblemReportStore(
      directory: root.path,
      keepOutOfBackup: (folder) async {
        expect(Directory(folder).existsSync(), isTrue);
        excluded.add(folder);
      },
    );
    await store.save(await store.load());

    expect(excluded, [file.parent.path]);
  });

  test('a damaged file is set aside and the form starts empty', () async {
    file.createSync(recursive: true);
    file.writeAsStringSync('{"installationId": "abc", "dra');

    final data = await open().load();

    expect(data.draft, isNull);
    expect(data.sent, isEmpty);
    expect(data.installationId, isNot('abc'));
    expect(File('${file.path}.damaged').existsSync(), isTrue);
    expect((await open().load()).installationId, data.installationId);
  });

  // People attach the log to public bug reports.
  test('a damaged file leaves none of its text in the log', () async {
    final store = open();
    final draft = ProblemReportDraft.create().copyWith(title: 'Private words');
    await store.save((await store.load()).withDraft(draft));
    final text = file.readAsStringSync();
    final lines = <LogEntry>[];
    final subscription = LoggerService.logStream.listen(lines.add);
    addTearDown(subscription.cancel);

    for (final secret in [draft.token, draft.title]) {
      file.writeAsStringSync(
        text.substring(0, text.indexOf(secret) + secret.length),
      );
      await open().load();
    }
    await Future<void>.delayed(Duration.zero);

    final log = lines.map((line) => line.message).join('\n');
    expect(log, contains('damaged'));
    expect(log, isNot(contains(draft.token.substring(32))));
    expect(log, isNot(contains('words')));
  });

  test('a write that fails leaves the damaged file where it was', () async {
    final store = open();
    final first = await store.load();
    await store.save(
      first.withDraft(ProblemReportDraft.create()).copyWith(sent: [sent]),
    );
    file.writeAsStringSync(
      file.readAsStringSync().replaceFirst('"kind":"bug"', '"kind":"other"'),
    );
    // Stands in for a full disk: the new text cannot be written.
    final obstacle = Directory('${file.path}.tmp')..createSync();
    expect((await open().load()).sent, hasLength(1));
    obstacle.deleteSync();

    final back = await open().load();

    expect(back.sent, hasLength(1));
    expect(back.installationId, first.installationId);
    expect(File('${file.path}.damaged').existsSync(), isTrue);
  });

  test('a damaged part does not cost the others', () async {
    final store = open();
    final first = await store.load();
    await store.save(
      first
          .withDraft(ProblemReportDraft.create())
          .copyWith(sent: [sent, sent, sent]),
    );
    file.writeAsStringSync(
      file
          .readAsStringSync()
          .replaceFirst('"kind":"bug"', '"kind":"question"')
          .replaceFirst('"issueNumber":6071', '"issueNumber":"many"'),
    );

    final data = await open().load();

    expect(data.installationId, first.installationId);
    expect(data.draft, isNull);
    expect(data.sent, hasLength(2));
    expect(File('${file.path}.damaged').existsSync(), isTrue);
    expect((await open().load()).sent, hasLength(2));
  });

  test('a file that cannot be read is moved aside, never replaced', () async {
    const unreadable = [0x7B, 0xFF, 0xFE, 0x7D];
    file.createSync(recursive: true);
    file.writeAsBytesSync(unreadable);

    final store = open();
    final data = await store.load();
    expect(data.draft, isNull);
    expect(file.readAsBytesSync(), unreadable);

    await store.save(data);
    expect(File('${file.path}.damaged').readAsBytesSync(), unreadable);
    expect((await open().load()).installationId, data.installationId);
  });

  test('a file that was only locked keeps its sent reports', () async {
    final before = open();
    final first = await before.load();
    await before.save(first.copyWith(sent: [sent]));
    final text = file.readAsStringSync();
    file.writeAsBytesSync(const [0x7B, 0xFF, 0xFE, 0x7D]);
    final store = open();
    final empty = await store.load();
    file.writeAsStringSync(text);

    final draft = ProblemReportDraft.create().copyWith(title: 'New');
    await store.save(empty.withDraft(draft));

    final back = await open().load();
    expect(back.sent.single.token, sent.token);
    expect(back.installationId, first.installationId);
    expect(back.draft?.title, 'New');
  });

  test('a file damaged after it was read is set aside too', () async {
    final store = open();
    final data = (await store.load()).copyWith(sent: [sent]);
    await store.save(data);
    file.writeAsStringSync('{"installationId": "abc", "dra');

    await store.save(data.withDraft(ProblemReportDraft.create()));

    final back = await open().load();
    expect(back.sent.single.token, sent.token);
    expect(back.installationId, data.installationId);
    expect(
      File('${file.path}.damaged').readAsStringSync(),
      startsWith('{"installationId": "abc"'),
    );
  });

  test('a folder that cannot be written still gives an empty form', () async {
    File(p.join(root.path, 'problem_report')).writeAsStringSync('in the way');

    final data = await open().load();

    expect(data.installationId, isNotEmpty);
    expect(data.draft, isNull);
  });

  test('of two overlapping saves the later one wins', () async {
    final store = open();
    final data = await store.load();
    ProblemReportDraft titled(String title) =>
        ProblemReportDraft.create().copyWith(title: title);

    await Future.wait([
      store.save(data.withDraft(titled('a' * 5000))),
      store.save(data.withDraft(titled('second'))),
    ]);

    expect((await open().load()).draft?.title, 'second');
  });

  test('a removal right after a send is the last word', () async {
    final store = open();
    final data = await store.load();

    await Future.wait([
      store.save(data.copyWith(sent: [sent])),
      store.save(data),
    ]);

    expect((await open().load()).sent, isEmpty);
  });

  // Every browser tab reads the storage once and then works on its own copy.
  group('two browser tabs', () {
    late ProblemReportStore here;
    late ProblemReportStore there;
    late ProblemReportData start;
    late ProblemReportData theirs;
    final draft = ProblemReportDraft.create().copyWith(title: 'Draft');
    final edited = draft.copyWith(title: 'Edited here');
    final other = SentReport(
      reportId: 'other',
      token: 'other secret',
      title: 'Another one',
      issueNumber: 6072,
      issueUrl: sent.issueUrl,
      sentAt: sent.sentAt,
    );

    final publishedDraft = SentReport(
      reportId: draft.reportId,
      token: draft.token,
      title: draft.title,
      issueNumber: 6073,
      issueUrl: sent.issueUrl,
      sentAt: sent.sentAt,
    );

    setUp(() async {
      final first = open();
      final empty = await first.load();
      await first.save(empty.withDraft(draft).copyWith(sent: [sent]));
      here = open();
      there = open();
      theirs = await there.load();
      start = await here.load();
    });

    test('a draft leaves a report the other one sent alone', () async {
      await there.save(
        theirs.withDraft(null).copyWith(sent: [other, ...theirs.sent]),
      );

      await here.save(start.withDraft(edited));

      final back = await open().load();
      expect(
        [for (final report in back.sent) report.token],
        [other.token, sent.token],
      );
      expect(back.draft?.title, 'Edited here');
    });

    test('a removed report stays removed', () async {
      await there.save(theirs.copyWith(sent: []));

      await here.save(start.withDraft(edited));

      expect((await open().load()).sent, isEmpty);
    });

    test('a removal leaves the draft and the other reports alone', () async {
      await there.save(
        theirs
            .withDraft(draft.copyWith(title: 'Edited there'))
            .copyWith(sent: [other, ...theirs.sent]),
      );

      await here.save(start.copyWith(sent: []));

      final back = await open().load();
      expect(back.sent.single.token, other.token);
      expect(back.draft?.title, 'Edited there');
    });

    test('a finished draft does not take a new one with it', () async {
      final next = ProblemReportDraft.create().copyWith(title: 'Next');
      await there.save(theirs.withDraft(next));

      await here.save(start.withDraft(null));

      expect((await open().load()).draft?.title, 'Next');
    });

    group('when the draft was published there and edited here', () {
      setUp(() async {
        await here.save(start.withDraft(edited));
        await there.save(
          theirs
              .withDraft(null)
              .copyWith(sent: [publishedDraft, ...theirs.sent]),
        );
        final back = await open().load();
        expect(back.draft?.title, 'Edited here');
        expect(back.draft?.reportId, isNot(draft.reportId));
      });

      // The text goes on under a report ID that this tab does not know.
      test('discarding the edit forgets it', () async {
        await here.save(start.withDraft(null));

        final back = await open().load();
        expect(back.draft, isNull);
        expect(back.sent.first.reportId, draft.reportId);
      });

      test('a new draft begun there outlives the discard', () async {
        final next = ProblemReportDraft.create().copyWith(title: 'Next');
        await there.save((await there.load()).withDraft(next));

        await here.save(start.withDraft(null));

        expect((await open().load()).draft?.title, 'Next');
      });

      test('a later edit does not take the published ID back', () async {
        await here.save(
          start.withDraft(edited.copyWith(title: 'Edited again')),
        );

        final back = await open().load();
        expect(back.draft?.title, 'Edited again');
        expect(back.draft?.reportId, isNot(draft.reportId));
        expect(back.sent.first.reportId, draft.reportId);
      });
    });

    test('switching the log on keeps text typed there', () async {
      await there.save(theirs.withDraft(draft.copyWith(title: 'Edited there')));
      await here.save(start.withDraft(draft.copyWith(includeLog: true)));

      final back = (await open().load()).draft;
      expect(back?.title, 'Edited there');
      expect(back?.includeLog, isTrue);
    });

    group('while a send is under way here', () {
      const pending = (
        title: 'Draft',
        fingerprint: 'abc',
        textHash: 'def',
        hasLog: false,
        sentAt: null,
      );
      const theirPending = (
        title: 'x',
        fingerprint: 'x',
        textHash: 'x',
        hasLog: false,
        sentAt: null,
      );
      late ProblemReportData sending;
      setUp(() async {
        sending = start.withDraft(draft.withUnconfirmed([pending]));
      });

      test('its record leaves an edit made there alone', () async {
        await there.save(
          theirs.withDraft(draft.copyWith(title: 'Edited there')),
        );

        await here.save(sending);

        final back = (await open().load()).draft;
        expect(back?.title, 'Edited there');
        expect(back?.unconfirmed, [pending]);
      });

      test('an edit made there keeps its record', () async {
        await here.save(sending);

        await there.save(
          theirs.withDraft(draft.copyWith(title: 'Edited there')),
        );

        final back = (await open().load()).draft;
        expect(back?.title, 'Edited there');
        expect(back?.reportId, draft.reportId);
        expect(back?.unconfirmed, [pending]);
      });

      test('a failure takes back its own record only', () async {
        await here.save(sending);
        await there.save(
          theirs.withDraft(
            draft.copyWith(title: 'Edited there').withUnconfirmed([
              theirPending,
            ]),
          ),
        );

        await here.save(start.withDraft(draft));

        final back = (await open().load()).draft;
        expect(back?.title, 'Edited there');
        expect(back?.unconfirmed, [theirPending]);
      });

      for (final (name, left) in [
        ('', null),
        (' beside text left over here', draft.asNewReport()),
      ]) {
        test(
          'publication$name leaves an edit made there as a new report',
          () async {
            await here.save(sending);
            await there.save(
              theirs.withDraft(draft.copyWith(title: 'Edited there')),
            );

            await here.save(
              sending
                  .withDraft(left)
                  .copyWith(sent: [publishedDraft, ...sending.sent]),
            );

            final back = await open().load();
            expect(back.sent.first.reportId, draft.reportId);
            expect(back.draft?.title, 'Edited there');
            expect(back.draft?.reportId, isNot(draft.reportId));
            expect(back.draft?.token, isNot(draft.token));
            expect(back.draft?.unconfirmed, isEmpty);
          },
        );
      }

      test('a new draft begun there outlives it', () async {
        final next = ProblemReportDraft.create().copyWith(title: 'Next');
        await there.save(theirs.withDraft(next));

        await here.save(sending);
        expect((await open().load()).draft?.title, 'Next');

        await here.save(
          sending
              .withDraft(draft.asNewReport())
              .copyWith(sent: [publishedDraft, ...sending.sent]),
        );
        final back = await open().load();
        expect(back.draft?.reportId, next.reportId);
        expect(back.sent.first.reportId, draft.reportId);
      });

      group('and a new draft begun there takes its place', () {
        final next = ProblemReportDraft.create().copyWith(title: 'Next');

        Future<void> expectRecordKept() async {
          final back = await open().load();
          expect(back.draft?.title, 'Next');
          expect(back.draft?.unconfirmed, isEmpty);
          final report = back.unsettled.single;
          expect(report.reportId, draft.reportId);
          expect(report.token, draft.token);
          expect(report.sends, [pending]);
        }

        test('before the send, its record is kept', () async {
          await there.save(theirs.withDraft(next));
          await here.save(sending);

          await expectRecordKept();
        });

        test('after the send, its record is kept', () async {
          await here.save(sending);
          await there.save(theirs.withDraft(next));

          await expectRecordKept();
        });

        test('a refusal ends the record', () async {
          await there.save(theirs.withDraft(next));
          await here.save(sending);

          await here.save(sending.withDraft(draft));

          final back = await open().load();
          expect(back.unsettled, isEmpty);
          expect(back.draft?.title, 'Next');
        });

        test('publication ends the record', () async {
          await there.save(theirs.withDraft(next));
          await here.save(sending);

          await here.save(
            sending
                .withDraft(null)
                .copyWith(sent: [publishedDraft, ...sending.sent]),
          );

          final back = await open().load();
          expect(back.unsettled, isEmpty);
          expect(back.sent.first.reportId, draft.reportId);
          expect(back.draft?.title, 'Next');
        });

        test('an edit here takes the record back with the draft', () async {
          await there.save(theirs.withDraft(next));
          await here.save(sending);

          await here.save(sending.withDraft(edited.withUnconfirmed([pending])));

          final back = await open().load();
          expect(back.draft?.title, 'Edited here');
          expect(back.draft?.unconfirmed, [pending]);
          expect(back.unsettled, isEmpty);
        });
      });

      test('discarding the draft there keeps a send it never saw', () async {
        await here.save(sending);

        await there.save(theirs.withDraft(null));

        final back = await open().load();
        expect(back.draft, isNull);
        expect(back.unsettled.single.sends, [pending]);
      });

      test('a draft discarded there comes back here with its record', () async {
        await here.save(sending);
        final seen = await there.load();
        await there.save(seen.withDraft(null));

        await here.save(sending.withDraft(draft.withUnconfirmed([pending])));

        final back = await open().load();
        expect(back.draft?.unconfirmed, [pending]);
        expect(back.unsettled, isEmpty);
      });

      test('discarding a draft known to be unsettled forgets it', () async {
        await here.save(sending);

        await here.save(sending.withDraft(null));

        final back = await open().load();
        expect(back.draft, isNull);
        expect(back.unsettled, isEmpty);
      });

      test('an edit here still replaces a new draft begun there', () async {
        await there.save(
          theirs.withDraft(ProblemReportDraft.create().copyWith(title: 'Next')),
        );

        await here.save(start.withDraft(edited));

        expect((await open().load()).draft?.title, 'Edited here');
      });

      test('publication ends the draft nobody changed', () async {
        await here.save(sending);

        await here.save(
          sending
              .withDraft(null)
              .copyWith(sent: [publishedDraft, ...sending.sent]),
        );

        expect((await open().load()).draft, isNull);
      });
    });

    test('a newer state is not set back', () async {
      await there.save(
        theirs.copyWith(
          sent: [theirs.sent.single.copyWith(state: SentReportState.open)],
        ),
      );

      await here.save(start.withDraft(edited));

      final back = await open().load();
      expect(back.sent.single.state, SentReportState.open);
    });
  });
}
