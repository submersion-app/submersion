import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/auto_update/domain/entities/update_status.dart';
import 'package:submersion/features/auto_update/presentation/update_status_text.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

void main() {
  final l10n = AppLocalizationsEn();
  String text(UpdateStatus status) => updateStatusText(status, l10n);

  test('names the version when the updater gives one', () {
    expect(
      text(const UpdateAvailable(version: '1.8.9')),
      'Version 1.8.9 available',
    );
    expect(
      text(const ReadyToInstall(version: '1.8.9')),
      'Version 1.8.9 ready to install',
    );
  });

  /// WinSparkle reports updates without a version.
  test('says update when there is no version', () {
    expect(text(const UpdateAvailable()), 'Update available');
    expect(text(const ReadyToInstall()), 'Update ready to install');
  });

  test('shows an error message, or a plain failure when there is none', () {
    expect(text(const UpdateError(message: 'offline')), 'Error: offline');
    expect(text(const UpdateError(message: '')), "Couldn't check for updates");
  });

  test('keeps the other states as they were', () {
    expect(text(const UpToDate()), 'Up to date');
    expect(text(const Checking()), 'Checking...');
    expect(text(const Downloading(progress: 0.5)), 'Downloading... 50%');
  });
}
