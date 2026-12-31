@TestOn('browser')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:shared_preferences_web/shared_preferences_web.dart';
import 'package:web/web.dart' as web;

import 'package:submersion/features/problem_report/data/problem_report_store.dart';
import 'package:submersion/features/problem_report/domain/sent_report.dart';

/// Each store stands for a tab: they share the browser's storage and its
/// locks, and nothing else.
void main() {
  setUp(() {
    final before = SharedPreferencesAsyncPlatform.instance;
    SharedPreferencesAsyncPlatform.instance = SharedPreferencesAsyncWeb();
    web.window.localStorage.clear();
    addTearDown(() {
      web.window.localStorage.clear();
      SharedPreferencesAsyncPlatform.instance = before;
    });
  });

  SentReport report(int number) => SentReport(
    reportId: 'report-$number',
    token: 'token-$number',
    title: 'Report $number',
    issueNumber: number,
    issueUrl: Uri.parse(
      'https://github.com/submersion-app/submersion/issues/$number',
    ),
    sentAt: DateTime.utc(2026, 12, 22, 12),
  );

  test('tabs that save at the same time lose no sent report', () async {
    final tabs = [for (var i = 0; i < 5; i++) ProblemReportStore()];
    final loaded = await Future.wait([for (final tab in tabs) tab.load()]);
    expect({for (final data in loaded) data.installationId}, hasLength(1));

    await Future.wait([
      for (final (i, tab) in tabs.indexed)
        tab.save(loaded[i].copyWith(sent: [report(i)])),
    ]);

    final back = await ProblemReportStore().load();
    expect(
      {for (final sent in back.sent) sent.token},
      {for (var i = 0; i < 5; i++) 'token-$i'},
    );
    expect(back.installationId, loaded.first.installationId);
  });
}
