import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'package:submersion/core/services/images/profile_photo_codec.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/dive_centers/presentation/editing/dive_center_edit_fields.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/stamp_editor_dialog.dart';
import 'package:submersion/features/dive_centers/presentation/widgets/stamp_view.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/profile_photo/profile_photo_crop_mask.dart';
import 'package:submersion/shared/widgets/profile_photo/profile_photo_picker.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// Takes a stamp photo, cropped square, or null when the diver cancelled.
typedef StampPhotoPicker = Future<Uint8List?> Function(BuildContext context);

/// Turns a stamp photo into the stamp's SVG, or null when the diver cancelled.
typedef StampPhotoEditor =
    Future<String?> Function(BuildContext context, Uint8List photo);

/// The Stamp card's editor (issue #6013): the stamp with Replace and
/// Remove, or a hint and Add. A new stamp is photographed or picked,
/// cropped, then traced and tuned in the stamp editor; the sitting holds it
/// until Save.
class DiveCenterStampCardEditor extends StatelessWidget {
  const DiveCenterStampCardEditor({
    super.key,
    required this.session,
    @visibleForTesting this.pickPhoto = _pickPhoto,
    @visibleForTesting this.editStamp = _editStamp,
  });

  final EditSession<DiveCenter> session;
  final StampPhotoPicker pickPhoto;
  final StampPhotoEditor editStamp;

  /// The crop outline: a square with barely rounded corners, since a stamp
  /// may be round or rectangular and the tracer trims to the ink anyway. A
  /// wide stamp fits by zooming out, as [ImageEncodeSpec.stampSource] allows.
  static const _cropMask = ProfilePhotoCropMask.roundedSquare(
    cornerFraction: 0.04,
  );

  static Future<Uint8List?> _pickPhoto(BuildContext context) async {
    final result = await pickProfilePhoto(
      context: context,
      // Remove is the card's own button, not the photo sheet's.
      hasPhoto: false,
      allowContacts: false,
      sheetTitle: context.l10n.diveCenters_field_stamp,
      cropMask: _cropMask,
      encodeSpec: ImageEncodeSpec.stampSource,
    );
    return result?.bytes;
  }

  static Future<String?> _editStamp(BuildContext context, Uint8List photo) =>
      showStampEditorDialog(context: context, photo: photo);

  Future<void> _add(BuildContext context) async {
    final photo = await pickPhoto(context);
    if (photo == null || !context.mounted || session.isDisposed) return;
    final svg = await editStamp(context, photo);
    if (svg == null || session.isDisposed) return;
    session.set(diveCenterStampField, svg);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        final l10n = context.l10n;
        final theme = Theme.of(context);
        final stamp = drawableStamp(session.valueOf(diveCenterStampField));
        if (stamp == null) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.diveCenters_stamp_emptyHint,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: Spacing.s12),
              FilledButton.tonalIcon(
                onPressed: () => _add(context),
                icon: const Icon(Icons.add_a_photo_outlined),
                label: Text(l10n.diveCenters_stamp_add),
              ),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            StampView(stamp: stamp),
            const SizedBox(height: Spacing.s12),
            Wrap(
              spacing: Spacing.s8,
              runSpacing: Spacing.s8,
              children: [
                OutlinedButton.icon(
                  onPressed: () => _add(context),
                  icon: const Icon(Icons.add_a_photo_outlined),
                  label: Text(l10n.diveCenters_stamp_replace),
                ),
                TextButton.icon(
                  onPressed: () => session.set(diveCenterStampField, null),
                  icon: const Icon(Icons.delete_outline),
                  label: Text(l10n.diveCenters_stamp_remove),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}
