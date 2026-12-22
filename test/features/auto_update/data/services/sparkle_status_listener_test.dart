import 'package:auto_updater/auto_updater.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/auto_update/data/services/sparkle_status_listener.dart';
import 'package:submersion/features/auto_update/domain/entities/update_status.dart';

void main() {
  late List<UpdateStatus> reported;
  late SparkleStatusListener listener;

  setUp(() {
    reported = [];
    listener = SparkleStatusListener(reported.add);
  });

  AppcastItem item({String? display, String? version}) =>
      AppcastItem(displayVersionString: display, versionString: version);

  group('macOS (Sparkle events carry the appcast item)', () {
    test('a found update reports its display version, no download link', () {
      listener.onUpdaterUpdateAvailable(item(display: '1.8.9', version: '412'));

      expect(reported, [const UpdateAvailable(version: '1.8.9')]);
      expect((reported.single as UpdateAvailable).downloadUrl, isNull);
    });

    test('a downloaded update is ready to install', () {
      listener.onUpdaterUpdateDownloaded(item(display: '1.8.9'));

      expect(reported, [const ReadyToInstall(version: '1.8.9')]);
    });

    test('an update queued to install on quit is ready to install', () {
      listener.onUpdaterBeforeQuitForUpdate(item(display: '1.8.9'));

      expect(reported, [const ReadyToInstall(version: '1.8.9')]);
    });

    test('falls back to the build version when there is no display one', () {
      listener.onUpdaterUpdateAvailable(item(version: '412'));

      expect(reported, [const UpdateAvailable(version: '412')]);
    });

    test('no update found is up to date', () {
      listener.onUpdaterUpdateNotAvailable(UpdaterError('You are up to date'));

      expect(reported, [const UpToDate()]);
    });

    test('an error reports its message', () {
      listener.onUpdaterError(UpdaterError('The feed could not be read'));

      expect(reported, [
        const UpdateError(message: 'The feed could not be read'),
      ]);
    });

    /// Sparkle sends this once the feed has loaded, just before it reports
    /// found or not found, so it adds nothing a status could show.
    test('the feed loading reports nothing', () {
      listener.onUpdaterCheckingForUpdate(const Appcast(items: []));

      expect(reported, isEmpty);
    });
  });

  group('Windows (WinSparkle events carry no data)', () {
    test('a found update has no version', () {
      listener.onUpdaterUpdateAvailable(null);

      expect(reported, [const UpdateAvailable()]);
    });

    test('an update about to install has no version', () {
      listener.onUpdaterBeforeQuitForUpdate(null);

      expect(reported, [const ReadyToInstall()]);
    });

    test('an error has an empty message', () {
      listener.onUpdaterError(null);

      expect(reported, [const UpdateError(message: '')]);
    });

    test('a blank version counts as no version', () {
      listener.onUpdaterUpdateAvailable(item(display: '  ', version: ''));

      expect(reported, [const UpdateAvailable()]);
    });
  });
}
