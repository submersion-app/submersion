// Issue #5411: a diver could not find their backup copies, so the Backups
// page says where in each account they are kept.

import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/account_location.dart';
import 'package:submersion/features/backup/presentation/widgets/backup_copy_place.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  String? place(AccountKind kind, [AccountLocation? location]) =>
      backupCopyPlaceText(l10n, kind, location);

  WebDavAccountLocation webDav(String folder) => WebDavAccountLocation(
    serverUrl: 'https://webdav.example.com',
    username: 'diver',
    folder: folder,
  );

  S3AccountLocation s3(String prefix) => S3AccountLocation(
    displayHost: 's3.example.com',
    endpoint: 'https://s3.example.com',
    bucket: 'dives',
    region: 'us-east-1',
    prefix: prefix,
    pathStyle: true,
  );

  group('backupCopyPlaceText', () {
    test('WebDAV names the backup folder inside the sync folder', () {
      expect(
        place(AccountKind.webdav, webDav('Submersion')),
        'In Submersion/Submersion Backups',
      );
      expect(
        place(AccountKind.webdav, webDav('Apps/Submersion')),
        'In Apps/Submersion/Submersion Backups',
      );
    });

    test('WebDAV with an empty folder names the backup folder alone', () {
      expect(place(AccountKind.webdav, webDav('')), 'In Submersion Backups');
    });

    test('WebDAV with no location known names no folder', () {
      expect(place(AccountKind.webdav), isNull);
      expect(place(AccountKind.webdav, s3('x/')), isNull);
    });

    test('S3 names the bucket and the prefix', () {
      expect(
        place(AccountKind.s3, s3('submersion/')),
        'In dives/submersion/Submersion Backups',
      );
      expect(place(AccountKind.s3, s3('')), 'In dives/Submersion Backups');
    });

    test('S3 with no location known names no folder', () {
      expect(place(AccountKind.s3), isNull);
    });

    test('Dropbox names the app folder', () {
      expect(
        place(AccountKind.dropbox),
        'In Apps/Submersion/Submersion Backups',
      );
    });

    test('Git names the folder at the top of the repository', () {
      expect(place(AccountKind.git), 'In Submersion Backups');
    });

    test('Google Drive says its folder is hidden from Drive', () {
      final text = place(AccountKind.googledrive)!;
      expect(text, contains('Google Drive'));
      expect(text, contains('History'));
    });

    test('iCloud says its folder is hidden from iCloud Drive', () {
      final text = place(AccountKind.icloud)!;
      expect(text, contains('iCloud Drive'));
      expect(text, contains('History'));
    });

    test('a kind that holds no backups has no place', () {
      expect(place(AccountKind.adobeLightroom), isNull);
      expect(place(AccountKind.immich), isNull);
    });

    test('every locale words every place', () {
      for (final locale in AppLocalizations.supportedLocales) {
        final localized = lookupAppLocalizations(locale);
        for (final kind in AccountKind.values) {
          if (kind.isMediaConnector) continue;
          final text = backupCopyPlaceText(
            localized,
            kind,
            kind == AccountKind.s3 ? s3('x/') : webDav('x'),
          );
          expect(text, isNotNull, reason: '$locale $kind');
          expect(text!.trim(), isNotEmpty, reason: '$locale $kind');
        }
      }
    });
  });
}
