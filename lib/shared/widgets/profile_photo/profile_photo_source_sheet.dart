import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Where a profile photo comes from. [tagged] is the photos already in the
/// app that the person is tagged in. [files] is a phone's file browser; on
/// desktop and web [library] is already a file chooser.
enum ProfilePhotoSource { tagged, camera, library, files, contacts, remove }

/// Asks the user where the profile photo should come from.
///
/// Returns null if the sheet was dismissed without a choice. [title]
/// replaces the "Profile Photo" heading, for an image that is not a person's
/// photo (a dive center's logo).
///
/// Opened from a page's own build context, never from a dialog action:
/// `showModalBottomSheet` defaults to `useRootNavigator: false`, so a sheet
/// opened from inside a dialog would land on the shell navigator and paint
/// underneath that dialog's barrier (issue #1366).
Future<ProfilePhotoSource?> showProfilePhotoSourceSheet({
  required BuildContext context,
  required bool hasPhoto,
  required bool allowContacts,
  bool allowTagged = false,
  String? title,
}) {
  // defaultTargetPlatform rather than dart:io's Platform: web-safe, and
  // overridable in tests so the camera option can actually be exercised.
  final isMobile =
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android);

  return showModalBottomSheet<ProfilePhotoSource>(
    context: context,
    useSafeArea: true,
    builder: (sheetContext) {
      final l10n = sheetContext.l10n;
      // Scrolls: with every source offered the list is taller than a sheet
      // may be on a small phone.
      return SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(
                  title ?? l10n.profilePhoto_sheet_title,
                  style: Theme.of(sheetContext).textTheme.titleMedium,
                ),
              ),
              if (allowTagged)
                ListTile(
                  leading: const Icon(Icons.person_pin_outlined),
                  title: Text(l10n.profilePhoto_source_tagged),
                  onTap: () =>
                      Navigator.pop(sheetContext, ProfilePhotoSource.tagged),
                ),
              if (isMobile)
                ListTile(
                  leading: const Icon(Icons.camera_alt),
                  title: Text(l10n.profilePhoto_source_camera),
                  onTap: () =>
                      Navigator.pop(sheetContext, ProfilePhotoSource.camera),
                ),
              ListTile(
                leading: const Icon(Icons.photo_library),
                title: Text(
                  isMobile
                      ? l10n.profilePhoto_source_library
                      : l10n.profilePhoto_source_file,
                ),
                onTap: () =>
                    Navigator.pop(sheetContext, ProfilePhotoSource.library),
              ),
              // A phone's library is the system photo picker, which cannot
              // reach Downloads, Drive or the Files app (issue #5790).
              if (isMobile)
                ListTile(
                  leading: const Icon(Icons.folder_open),
                  title: Text(l10n.profilePhoto_source_files),
                  onTap: () =>
                      Navigator.pop(sheetContext, ProfilePhotoSource.files),
                ),
              if (allowContacts)
                ListTile(
                  leading: const Icon(Icons.contacts),
                  title: Text(l10n.profilePhoto_source_contacts),
                  onTap: () =>
                      Navigator.pop(sheetContext, ProfilePhotoSource.contacts),
                ),
              if (hasPhoto)
                ListTile(
                  leading: const Icon(Icons.delete_outline),
                  title: Text(l10n.profilePhoto_action_remove),
                  onTap: () =>
                      Navigator.pop(sheetContext, ProfilePhotoSource.remove),
                ),
            ],
          ),
        ),
      );
    },
  );
}
