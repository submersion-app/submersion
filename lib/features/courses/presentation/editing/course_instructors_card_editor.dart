import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/presentation/widgets/instructor_picker_field.dart';
import 'package:submersion/features/certifications/domain/entities/certification.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/courses/domain/entities/course_instructor.dart';
import 'package:submersion/features/courses/presentation/course_instructor_role_display.dart';
import 'package:submersion/features/courses/presentation/editing/course_edit_fields.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/widgets/forms/form_append_row.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';
import 'package:submersion/shared/widgets/record_editing/stored_follow.dart';
import 'package:submersion/shared/widgets/record_editing/text_keeping_caret.dart';

/// [entry] after a pick from the instructor picker: a buddy fills the name
/// and the number from their instructor card, overwriting both, so a buddy
/// with no card clears a stale number; clearing the pick keeps the text.
/// The role and position stay, as with instructorPicked on a single
/// instructor.
CourseInstructor courseInstructorPicked(
  CourseInstructor entry,
  Buddy? buddy,
  Certification? instructorCert,
) => buddy == null
    ? entry.copyWith(clearBuddyId: true)
    : entry.copyWith(
        buddyId: buddy.id,
        name: buddy.name,
        number: instructorCert?.cardNumber,
        clearNumber: instructorCert?.cardNumber == null,
      );

/// The Instructors card's editor (issue #5728): one row per person who
/// taught the course, each with a role, the instructor picker, a name and
/// a number, and Add instructor below them. A course with none shows one
/// blank row that joins the list only once something is written in it, so
/// opening the card changes nothing.
class CourseInstructorsCardEditor extends StatefulWidget {
  const CourseInstructorsCardEditor({super.key, required this.session});

  final EditSession<Course> session;

  @override
  State<CourseInstructorsCardEditor> createState() =>
      _CourseInstructorsCardEditorState();
}

class _CourseInstructorsCardEditorState
    extends State<CourseInstructorsCardEditor> {
  /// Moves when the stored list changes underneath (a sync), so the rows
  /// show the new values.
  final _followed = StoredFollow<Course, CourseInstructorsEdit>(
    courseInstructorsField,
  );

  /// The blank row of a course with none, kept until it is written in.
  late final CourseInstructor _draft = _newEntry();

  EditSession<Course> get _session => widget.session;

  CourseInstructor _newEntry() {
    final now = DateTime.now();
    return CourseInstructor(
      id: const Uuid().v4(),
      courseId: _session.stored.id,
      createdAt: now,
      updatedAt: now,
    );
  }

  CourseInstructorsEdit get _edit => _session.valueOf(courseInstructorsField);

  List<CourseInstructor> get _rows {
    final rows = _edit.entries;
    return rows.isEmpty ? [_draft] : rows;
  }

  void _set(List<CourseInstructor> rows, {String? removed}) {
    if (_session.isDisposed || _session.isFrozen) return;
    _session.set(courseInstructorsField, (
      entries: rows,
      removed: {..._edit.removed, ?removed},
    ));
  }

  void _replace(CourseInstructor updated) =>
      _set([for (final e in _rows) e.id == updated.id ? updated : e]);

  void _remove(CourseInstructor removed) => _set([
    for (final e in _edit.entries)
      if (e.id != removed.id) e,
  ], removed: removed.id);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ListenableBuilder(
      listenable: _session,
      builder: (context, _) {
        final rows = _rows;
        final generation = _followed.generationOf(_session);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, entry) in rows.indexed) ...[
              if (i > 0) const Divider(height: Spacing.s24),
              _InstructorRow(
                key: ValueKey((entry.id, generation)),
                index: i,
                entry: entry,
                onChanged: _replace,
                onRemove: () => _remove(entry),
              ),
            ],
            KeyedSubtree(
              key: const ValueKey('course-instructor-add'),
              child: FormAppendRow(
                label: l10n.courses_action_addInstructor,
                onTap: () => _set([..._rows, _newEntry()]),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// One person on the Instructors card.
class _InstructorRow extends StatefulWidget {
  const _InstructorRow({
    super.key,
    required this.index,
    required this.entry,
    required this.onChanged,
    required this.onRemove,
  });

  final int index;
  final CourseInstructor entry;
  final ValueChanged<CourseInstructor> onChanged;
  final VoidCallback onRemove;

  @override
  State<_InstructorRow> createState() => _InstructorRowState();
}

class _InstructorRowState extends State<_InstructorRow> {
  late final _name = TextEditingController(text: widget.entry.name ?? '');
  late final _number = TextEditingController(text: widget.entry.number ?? '');

  @override
  void didUpdateWidget(_InstructorRow old) {
    super.didUpdateWidget(old);
    // A buddy picked, or a sync, fills the text from outside the fields.
    _follow(_name, widget.entry.name);
    _follow(_number, widget.entry.number);
  }

  /// Shows [value] unless the text already reads as it. The two are compared
  /// as the field stores them, without the spaces around: a name typed back
  /// to the stored one with a space after it is still being typed.
  static void _follow(TextEditingController controller, String? value) {
    final text = value ?? '';
    if (controller.text.trim() == text.trim()) return;
    controller.replaceTextKeepingCaret(text);
  }

  @override
  void dispose() {
    _name.dispose();
    _number.dispose();
    super.dispose();
  }

  String _key(String part) => 'course-instructor-${widget.index}-$part';

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final entry = widget.entry;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<CourseInstructorRole>(
                key: ValueKey(_key('role')),
                initialValue: entry.role,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: l10n.courses_field_instructorRole,
                ),
                items: [
                  for (final role in CourseInstructorRole.values)
                    DropdownMenuItem(
                      value: role,
                      child: Text(
                        role.label(l10n),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (role) {
                  if (role != null) {
                    widget.onChanged(entry.copyWith(role: role));
                  }
                },
              ),
            ),
            IconButton(
              key: ValueKey(_key('remove')),
              tooltip: l10n.courses_action_removeInstructor,
              icon: const Icon(Icons.remove_circle_outline),
              onPressed: widget.onRemove,
            ),
          ],
        ),
        const SizedBox(height: Spacing.s16),
        InstructorPickerField(
          instructorId: entry.buddyId,
          onSelected: (buddy, card) =>
              widget.onChanged(courseInstructorPicked(entry, buddy, card)),
        ),
        const SizedBox(height: Spacing.s16),
        TextField(
          key: ValueKey(_key('name')),
          controller: _name,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(
            labelText: l10n.courses_field_instructorName,
            prefixIcon: const Icon(Icons.person),
          ),
          onChanged: (text) => widget.onChanged(entry.copyWith(name: text)),
        ),
        const SizedBox(height: Spacing.s16),
        TextField(
          key: ValueKey(_key('number')),
          controller: _number,
          decoration: InputDecoration(
            labelText: l10n.courses_field_instructorNumber,
            prefixIcon: const Icon(Icons.badge),
          ),
          onChanged: (text) => widget.onChanged(entry.copyWith(number: text)),
        ),
      ],
    );
  }
}
