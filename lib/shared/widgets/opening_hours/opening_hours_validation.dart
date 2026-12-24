import 'package:submersion/core/opening_hours/opening_hours.dart';
import 'package:submersion/core/opening_hours/opening_hours_validation.dart';
import 'package:submersion/shared/widgets/record_editing/edit_field.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// Whether an Opening hours card editing [field] can be saved. Hours already
/// stored that would fail (from a sync or an import) do not block saving.
bool openingHoursCanBeSaved<T>(
  EditSession<T> session,
  EditField<T, OpeningHours?> field,
) {
  final hours = session.valueOf(field);
  if (hours == null || invalidOpeningDays(hours).isEmpty) return true;
  return hours == field.read(session.stored);
}
