import 'package:submersion/features/diver_passport/presentation/editing/passport_card_ids.dart';
import 'package:submersion/features/diver_passport/presentation/editing/passport_edit_fields.dart';
import 'package:submersion/features/diver_passport/presentation/editing/passport_header_editor.dart';
import 'package:submersion/features/diver_passport/presentation/editing/passport_personal_info_editor.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/edit_card.dart';

/// The passport's cards that can be edited in place, by card id.
final Map<PassportCardId, EditCard<Diver>> passportEditCards = {
  PassportCardId.header: EditCard<Diver>(
    id: PassportCardId.header.name,
    title: (context) =>
        PassportCardId.header.localizedDisplayName(context.l10n),
    isEmpty: (_) => false,
    isValid: (session) => diverNameValid(session.valueOf(diverNameField)),
    editorBuilder: (context, session) => PassportHeaderEditor(session: session),
  ),
  PassportCardId.personalInfo: EditCard<Diver>(
    id: PassportCardId.personalInfo.name,
    title: (context) =>
        PassportCardId.personalInfo.localizedDisplayName(context.l10n),
    // Always on the page: with nothing filled in, it says so.
    isEmpty: (_) => false,
    isValid: (session) => diverEmailValid(session.valueOf(diverEmailField)),
    editorBuilder: (context, session) =>
        PassportPersonalInfoEditor(session: session),
  ),
};
