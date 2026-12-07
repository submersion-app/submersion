import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/auto_update/data/services/update_service.dart';
import 'package:submersion/features/auto_update/domain/entities/update_status.dart';
import 'package:submersion/features/auto_update/presentation/providers/update_providers.dart';
import 'package:submersion/features/auto_update/presentation/widgets/update_banner.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// Sparkle mid-download: it holds a user check until the download ends.
class _DownloadingUpdater extends UpdateService {
  int userChecks = 0;

  @override
  Future<UpdateStatus> checkForUpdate() async => const UpToDate();

  @override
  Future<UserUpdateCheck> checkForUpdateInteractively() async {
    userChecks++;
    return const UserUpdateCheck(UpToDate(), heldForBackgroundSession: true);
  }
}

void main() {
  late SharedPreferences prefs;

  setUp(() async {
    // Disable auto-update checks so the UpdateStatusNotifier constructor's
    // delayed timer callback returns immediately without reading more providers.
    SharedPreferences.setMockInitialValues({'auto_update_enabled': false});
    prefs = await SharedPreferences.getInstance();
  });

  Widget buildTestWidget(UpdateStatus status, {UpdateService? service}) {
    return ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        updateServiceProvider.overrideWith((ref) async => service),
        updateStatusProvider.overrideWith(
          (ref) => UpdateStatusNotifier(ref)..state = status,
        ),
      ],
      child: const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: Locale('en'),
        home: Scaffold(
          body: Column(
            children: [
              UpdateBanner(),
              Expanded(child: Placeholder()),
            ],
          ),
        ),
      ),
    );
  }

  group('UpdateBanner', () {
    testWidgets('shows nothing when UpToDate', (tester) async {
      await tester.pumpWidget(buildTestWidget(const UpToDate()));
      // Advance past the 5-second delayed timer in UpdateStatusNotifier.
      await tester.pump(const Duration(seconds: 6));

      expect(find.byType(MaterialBanner), findsNothing);
    });

    testWidgets('shows banner when UpdateAvailable', (tester) async {
      await tester.pumpWidget(
        buildTestWidget(
          const UpdateAvailable(
            version: '1.2.0',
            downloadUrl: 'https://example.com/update',
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 6));

      expect(find.textContaining('1.2.0'), findsOneWidget);
    });

    testWidgets('shows banner when ReadyToInstall', (tester) async {
      await tester.pumpWidget(
        buildTestWidget(
          const ReadyToInstall(version: '1.2.0', localPath: '/tmp/update'),
        ),
      );
      await tester.pump(const Duration(seconds: 6));

      expect(find.textContaining('1.2.0'), findsOneWidget);
    });

    testWidgets('says ready to install for a downloaded update', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildTestWidget(const ReadyToInstall(version: '1.8.9')),
      );
      await tester.pump(const Duration(seconds: 6));

      expect(find.text('Version 1.8.9 ready to install'), findsOneWidget);
      expect(find.text('Install'), findsOneWidget);
    });

    /// WinSparkle reports a found update without its version.
    testWidgets('shows a version-less update', (tester) async {
      await tester.pumpWidget(buildTestWidget(const UpdateAvailable()));
      await tester.pump(const Duration(seconds: 6));

      expect(find.text('Update available'), findsOneWidget);
      expect(find.text('Install'), findsOneWidget);
    });

    /// Sparkle shows nothing while it downloads the update silently, so
    /// Install says so rather than looking ignored (#5472).
    testWidgets('Install says the update is still downloading when held', (
      tester,
    ) async {
      final updater = _DownloadingUpdater();
      await tester.pumpWidget(
        buildTestWidget(
          const UpdateAvailable(version: '1.8.9'),
          service: updater,
        ),
      );
      await tester.pump(const Duration(seconds: 6));

      await tester.tap(find.text('Install'));
      await tester.pump();
      await tester.pump();

      expect(updater.userChecks, 1);
      expect(
        find.text(
          "The update is still downloading. Its window opens when it's ready.",
        ),
        findsOneWidget,
      );
    });

    testWidgets('can be dismissed', (tester) async {
      await tester.pumpWidget(
        buildTestWidget(
          const UpdateAvailable(
            version: '1.2.0',
            downloadUrl: 'https://example.com/update',
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 6));

      final dismissButton = find.byIcon(Icons.close);
      expect(dismissButton, findsOneWidget);

      await tester.tap(dismissButton);
      await tester.pump();

      expect(find.textContaining('1.2.0'), findsNothing);
    });
  });
}
