import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/buddies/data/services/contact_photo_loader.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/domain/services/name_suffix_split.dart';
import 'package:submersion/features/buddies/presentation/editing/buddy_edit_fields.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_tagged_photo_providers.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_favorite_button.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_tagged_photo_sheet.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/utils/contact_import_support.dart';
import 'package:submersion/shared/widgets/profile_photo/profile_avatar.dart';
import 'package:submersion/shared/widgets/profile_photo/profile_photo_picker.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/shared/widgets/record_editing/field_text_binding.dart';
import 'package:submersion/shared/widgets/record_editing/record_card_header.dart';

/// The buddy header block's editor (issue #4527, phase 3): the photo, the
/// name, which is required, its optional suffix (issue #5795), and the
/// favourite star.
///
/// The star is the page's own: it saves at once and is no part of the
/// sitting, so Discard leaves it (issue #6081). Only a new buddy's waits for
/// Save, there being no buddy to put it on before.
class BuddyHeaderCardEditor extends ConsumerStatefulWidget {
  const BuddyHeaderCardEditor({super.key, required this.session});

  final EditSession<Buddy> session;

  @override
  ConsumerState<BuddyHeaderCardEditor> createState() =>
      _BuddyHeaderCardEditorState();
}

class _BuddyHeaderCardEditorState extends ConsumerState<BuddyHeaderCardEditor> {
  EditSession<Buddy> get _session => widget.session;

  late final _name = FieldTextBinding<Buddy, String>(
    session: _session,
    field: buddyNameField,
    format: (v) => v,
    parse: FieldValue<String>.new,
  );

  late final _suffix = FieldTextBinding<Buddy, String?>(
    session: _session,
    field: buddyNameSuffixField,
    format: (v) => v ?? '',
    parse: FieldValue<String?>.new,
  );

  @override
  void dispose() {
    _name.dispose();
    _suffix.dispose();
    super.dispose();
  }

  /// Moves a trailing bracketed hint out of the name into the suffix, as an
  /// ordinary edit the diver then saves (issue #5795).
  void _moveToSuffix(({String name, String suffix}) split) {
    _session.set(buddyNameField, split.name);
    _session.set(buddyNameSuffixField, split.suffix);
  }

  /// Photos the buddy is tagged in, to choose among (issue #6282). A new
  /// buddy has none.
  bool get _hasTaggedPhotos =>
      ref
          .read(buddyTaggedPhotosProvider(_session.stored.id))
          .value
          ?.isNotEmpty ??
      false;

  Future<TaggedPhoto?> _pickTaggedPhoto(BuildContext context) {
    final typed = _session.valueOf(buddyNameField).trim();
    return showBuddyTaggedPhotoSheet(
      context,
      buddyId: _session.stored.id,
      name: typed.isEmpty ? _session.stored.name : typed,
    );
  }

  Future<void> _pickPhoto() async {
    final result = await pickProfilePhoto(
      context: context,
      hasPhoto: _session.valueOf(buddyPhotoField) != null,
      allowContacts: isContactImportSupported,
      contactPhotoLoader: loadContactPhoto,
      taggedPhotoLoader: _hasTaggedPhotos ? _pickTaggedPhoto : null,
    );
    if (result == null || _session.isDisposed) return;
    _session.set(buddyPhotoField, result.removed ? null : result.bytes);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    // Kept loaded while the editor shows, so the photo sheet knows at once
    // whether to offer them.
    ref.watch(buddyTaggedPhotosProvider(_session.stored.id));
    return ListenableBuilder(
      listenable: _session,
      builder: (context, _) {
        final name = _session.valueOf(buddyNameField);
        // Offered only while the suffix is empty, so it never overwrites one.
        final split = _session.valueOf(buddyNameSuffixField) == null
            ? splitTrailingSuffix(name)
            : null;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Semantics(
                button: true,
                label: l10n.profilePhoto_sheet_title,
                child: InkWell(
                  key: const ValueKey('buddy-edit-photo'),
                  customBorder: const CircleBorder(),
                  onTap: _pickPhoto,
                  child: Stack(
                    children: [
                      ProfileAvatar(
                        photo: _session.valueOf(buddyPhotoField),
                        // As the page draws them.
                        initials: _session.working.initials,
                        radius: 50,
                        textStyle: TextStyle(
                          fontSize: 36,
                          fontWeight: FontWeight.bold,
                          color: theme.colorScheme.onPrimaryContainer,
                        ),
                      ),
                      Positioned(
                        bottom: 0,
                        right: 0,
                        child: ExcludeSemantics(
                          child: CircleAvatar(
                            radius: 16,
                            backgroundColor: theme.colorScheme.primary,
                            child: Icon(
                              Icons.camera_alt,
                              size: 16,
                              color: theme.colorScheme.onPrimary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('buddy-edit-name'),
                    controller: _name.controller,
                    autofocus: RecordCardFrameScope.autofocusOf(context),
                    textCapitalization: TextCapitalization.words,
                    decoration: InputDecoration(
                      labelText: l10n.buddies_field_nameRequired,
                      prefixIcon: const Icon(Icons.person),
                      hintText: l10n.buddies_field_nameHint,
                      errorText: buddyNameValid(name)
                          ? null
                          : l10n.buddies_validation_nameRequired,
                    ),
                  ),
                ),
                if (_session.isNew)
                  _NewBuddyStar(session: _session)
                else
                  BuddyFavoriteButton(
                    buddyId: _session.stored.id,
                    isFavorite: _session.stored.isFavorite,
                  ),
              ],
            ),
            if (split != null)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  key: const ValueKey('buddy-edit-move-to-suffix'),
                  icon: const Icon(Icons.call_split),
                  label: Text(l10n.buddies_edit_moveToSuffix(split.suffix)),
                  onPressed: () => _moveToSuffix(split),
                ),
              ),
            const SizedBox(height: Spacing.s12),
            TextField(
              key: const ValueKey('buddy-edit-name-suffix'),
              controller: _suffix.controller,
              textCapitalization: TextCapitalization.words,
              inputFormatters: [
                LengthLimitingTextInputFormatter(buddyNameSuffixMaxLength),
              ],
              decoration: InputDecoration(
                labelText: l10n.buddies_field_nameSuffix,
                prefixIcon: const Icon(Icons.label_outline),
                helperText: l10n.buddies_field_nameSuffix_hint,
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The star of a buddy not yet created, held by the sitting until Save.
class _NewBuddyStar extends StatelessWidget {
  const _NewBuddyStar({required this.session});

  final EditSession<Buddy> session;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final favorite = session.valueOf(buddyFavoriteField);
    return IconButton(
      key: const ValueKey('buddy-edit-favorite'),
      icon: Icon(
        favorite ? Icons.star : Icons.star_border,
        color: favorite ? Theme.of(context).colorScheme.primary : null,
      ),
      tooltip: favorite
          ? l10n.diveLog_detail_tooltip_removeFromFavorites
          : l10n.diveLog_detail_tooltip_addToFavorites,
      onPressed: () => session.set(buddyFavoriteField, !favorite),
    );
  }
}
