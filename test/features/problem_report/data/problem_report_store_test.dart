import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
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
}
