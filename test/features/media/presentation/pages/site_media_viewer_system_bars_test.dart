import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/presentation/pages/site_media_viewer_page.dart';
import 'package:submersion/features/media/presentation/providers/site_media_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

import '../../../../helpers/system_ui_calls.dart';

void main() {
  testWidgets('closing shows both system bars before going edge to edge', (
    tester,
  ) async {
    // edgeToEdge alone does nothing below Android 10, which left Android 8
    // and 9 without status and navigation bars after the viewer (#5987).
    final calls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        calls.add(call);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          mediaForSiteProvider(
            'site-1',
          ).overrideWith((ref) async => const <MediaItem>[]),
        ],
        child: const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: SiteMediaViewerPage(
            siteId: 'site-1',
            initialMediaId: 'x',
            scope: SiteViewerScope.attachments,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      systemUiCalls(calls).last,
      'SystemChrome.setEnabledSystemUIMode SystemUiMode.immersiveSticky',
    );
    final opened = calls.length;

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();

    expect(systemUiCalls(calls.skip(opened)), restoreSystemBarsCalls);
  });
}
