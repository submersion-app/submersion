import 'package:flutter/material.dart';

import 'package:submersion/core/opening_hours/opening_hours.dart';
import 'package:submersion/core/opening_hours/opening_hours_validation.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/shared/widgets/forms/form_style.dart';
import 'package:submersion/shared/widgets/opening_hours/opening_hours_validation.dart';
import 'package:submersion/shared/widgets/opening_hours/opening_schedule_editor.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/record_editing/edit_field.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// The editor of an Opening hours card, on a dive site (issue #5073) or a
/// dive center (#4667): open 24/7, or one or more weekly schedules with
/// optional seasons, and a note.
class OpeningHoursCardEditor<T> extends StatefulWidget {
  const OpeningHoursCardEditor({
    super.key,
    required this.session,
    required this.field,
  });

  final EditSession<T> session;

  /// The record's opening hours; none is written when they hold nothing.
  final EditField<T, OpeningHours?> field;

  @override
  State<OpeningHoursCardEditor<T>> createState() =>
      _OpeningHoursCardEditorState<T>();
}

class _OpeningHoursCardEditorState<T> extends State<OpeningHoursCardEditor<T>> {
  late final TextEditingController _note = TextEditingController(
    text: _hours.note ?? '',
  );

  /// A stable identity per schedule, so deleting one keeps the others'
  /// name fields with their own schedules.
  List<int> _ids = [];
  int _nextId = 0;

  OpeningHours get _hours =>
      widget.session.valueOf(widget.field) ?? OpeningHours.empty;

  /// Hours with nothing in them are no hours.
  void _set(OpeningHours hours) =>
      widget.session.set(widget.field, hours.isEmpty ? null : hours);

  List<int> _idsFor(int count) {
    if (_ids.length != count) {
      _ids = [for (var i = 0; i < count; i++) _nextId++];
    }
    return _ids;
  }

  @override
  void initState() {
    super.initState();
    widget.session.addListener(_followNote);
  }

  /// Shows a note set from outside the card, as Search for details sets a
  /// dive center's. Blanks typed here may be stored as no note, so only a
  /// different text is one from outside.
  void _followNote() {
    final note = _hours.note ?? '';
    if (note.trim() != _note.text.trim()) _note.text = note;
  }

  /// Another sitting (a retake after a whole-record operation): show its
  /// note, and give its schedules fresh editors.
  @override
  void didUpdateWidget(OpeningHoursCardEditor<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session == widget.session) return;
    oldWidget.session.removeListener(_followNote);
    widget.session.addListener(_followNote);
    _note.text = _hours.note ?? '';
    _ids = [];
  }

  @override
  void dispose() {
    widget.session.removeListener(_followNote);
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: widget.session,
      builder: (context, _) {
        final hours = _hours;
        final ids = _idsFor(hours.schedules.length);
        final invalid = invalidOpeningDays(hours);
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: FormStyle.rowInset),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SwitchListTile(
                key: const ValueKey('hours_always_open'),
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.diveSites_hours_alwaysOpen),
                value: hours.alwaysOpen,
                onChanged: (on) => _set(hours.copyWith(alwaysOpen: on)),
              ),
              if (!hours.alwaysOpen) ...[
                if (hours.schedules.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: Spacing.s4),
                    child: Text(
                      l10n.diveSites_hours_noSchedule,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                for (var i = 0; i < hours.schedules.length; i++)
                  OpeningScheduleEditor(
                    key: ValueKey('hours_schedule_editor_${ids[i]}'),
                    index: i,
                    schedule: hours.schedules[i],
                    invalidDays: {
                      for (final (s, d) in invalid)
                        if (s == i) d,
                    },
                    onChanged: (schedule) => _set(
                      hours.copyWith(
                        schedules: [...hours.schedules]..[i] = schedule,
                      ),
                    ),
                    onDelete: () {
                      _ids = [...ids]..removeAt(i);
                      _set(
                        hours.copyWith(
                          schedules: [...hours.schedules]..removeAt(i),
                        ),
                      );
                    },
                  ),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    key: const ValueKey('hours_add_schedule'),
                    icon: const Icon(Icons.add),
                    label: Text(l10n.diveSites_hours_addSchedule),
                    onPressed: () {
                      _ids = [...ids, _nextId++];
                      _set(
                        hours.copyWith(
                          schedules: [
                            ...hours.schedules,
                            OpeningSchedule.closed,
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
              if (invalid.isNotEmpty &&
                  !openingHoursCanBeSaved(widget.session, widget.field))
                Padding(
                  padding: const EdgeInsets.only(bottom: Spacing.s8),
                  child: Text(
                    l10n.diveSites_hours_invalid,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              TextField(
                key: const ValueKey('hours_note'),
                controller: _note,
                maxLines: 3,
                minLines: 1,
                decoration: InputDecoration(
                  labelText: l10n.diveSites_hours_note,
                  hintText: l10n.diveSites_hours_note_hint,
                ),
                onChanged: (text) => _set(
                  text.trim().isEmpty
                      ? _hours.copyWith(clearNote: true)
                      : _hours.copyWith(note: text),
                ),
              ),
              const SizedBox(height: Spacing.s8),
            ],
          ),
        );
      },
    );
  }
}
