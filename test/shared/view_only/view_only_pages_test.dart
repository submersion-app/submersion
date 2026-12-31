import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/view_only_app.dart';

/// The pages a view-only browser opens (issue #4165), through the app's own
/// router and on a full logbook behind the real write lock: none offers a
/// control that adds, edits or deletes, and opening one writes nothing.
const _pages = [
  '/dashboard',
  '/dives',
  '/dives/:diveId',
  '/sites',
  '/sites/:siteId',
  '/trips',
  '/trips/:tripId',
  '/trips/next-trip',
  '/equipment',
  '/equipment/:equipmentId',
  '/equipment/:equipmentId/gear-passport',
  '/equipment/tank',
  '/equipment/tank/passport',
  '/equipment/rebreather',
  '/equipment/sets/:setId',
  '/buddies',
  '/buddies/:buddyId',
  '/certifications',
  '/certifications/:certificationId',
  '/certifications/wallet',
  '/courses/:courseId',
  '/dive-centers',
  '/dive-centers/:centerId',
  '/documents',
  '/documents/:documentId',
  '/species',
  '/species/:speciesId',
  '/incidents',
  '/tracks',
  '/tracks/gps/:id',
  '/media',
  '/search',
  '/records',
  '/dives/search',
  '/sites/map',
  '/dive-centers/map',
  '/insights',
  '/insights/overview',
  '/insights/gas',
  '/insights/progression',
  '/insights/conditions',
  '/insights/social',
  '/insights/geographic',
  '/insights/marine-life',
  '/insights/time-patterns',
  '/insights/equipment',
  '/insights/observations',
  '/insights/connections',
  '/planning/planned-dives',
  '/pre-dive-sessions',
  '/settings/change-log',
  '/settings/data-quality',
  '/settings/diver-profile',
  '/settings/diver-profile/emergency-card',
];

/// The icons of controls that change a record.
final _changing = {
  Icons.add,
  Icons.add_circle_outline,
  Icons.add_location,
  Icons.add_location_alt,
  Icons.add_location_alt_outlined,
  Icons.add_photo_alternate_outlined,
  Icons.edit,
  Icons.edit_outlined,
  Icons.edit_note,
  Icons.delete,
  Icons.delete_outline,
  Icons.delete_forever,
  Icons.person_add,
  Icons.playlist_add,
  Icons.bookmark_add_outlined,
  Icons.file_open_outlined,
  // A record's unlock button, and a computer's firmware log.
  Icons.lock_outline,
  Icons.system_update_alt,
};

/// Controls that carry one of those icons and change nothing: what they say.
const _readingLabels = {'Ask a what-if'};
const _readingTooltips = {'Zoom in'};

/// The planner, which works from a copy of the dive.
const _readingEntries = {'planRepetitive'};

void main() {
  for (final (name, size) in [
    ('phone', const Size(400, 4000)),
    // No taller than a world map can fill.
    ('desktop', const Size(1280, 900)),
  ]) {
    testWidgets(
      'no page offers to change the logbook, on a $name',
      (tester) => withViewOnlyApp(tester, size, (app) async {
        final offered = <String>[];
        for (final page in _pages) {
          await app.open(page);
          offered.addAll([
            for (final control in _changingControls(tester)) '$page: $control',
            for (final table in app.takeRefused()) '$page: wrote $table',
          ]);
        }
        expect(offered, isEmpty);
      }),
    );
  }
}

/// What the page on screen offers that would change the logbook.
Iterable<String> _changingControls(WidgetTester tester) sync* {
  for (final element in find.byType(FloatingActionButton).evaluate()) {
    yield 'a floating button "${_label(element)}"';
  }
  final buttons = find.byWidgetPredicate(
    (w) =>
        (w is ButtonStyleButton && w.enabled) ||
        (w is IconButton && w.onPressed != null) ||
        (w is ListTile && w.onTap != null),
  );
  for (final element in buttons.evaluate()) {
    final tooltip = switch (element.widget) {
      IconButton(:final tooltip) => tooltip,
      _ => null,
    };
    if (_readingTooltips.contains(tooltip)) continue;
    if (element.widget is ButtonStyleButton && _isIconButton(element)) continue;
    if (_changes(element) && !_readingLabels.contains(_label(element))) {
      yield 'a button "${tooltip ?? _label(element)}"';
    }
  }
  for (final element
      in find.byWidgetPredicate((w) => w is PopupMenuButton).evaluate()) {
    final entries =
        // The entries of a menu of any type.
        // ignore: avoid_dynamic_calls
        (element.widget as dynamic).itemBuilder(element) as List<Object?>;
    for (final entry in entries.whereType<PopupMenuItem<Object?>>()) {
      final child = entry.child;
      final icon = child is ListTile ? child.leading : null;
      if (icon is Icon &&
          _changing.contains(icon.icon) &&
          entry.enabled &&
          !_readingEntries.contains(entry.value)) {
        yield 'a menu entry "${entry.value}"';
      }
    }
  }
}

/// An [IconButton] draws itself with a button of this kind, already counted.
bool _isIconButton(Element element) {
  var inside = false;
  element.visitAncestorElements((ancestor) {
    inside = ancestor.widget is IconButton;
    return !inside && ancestor.widget is! Material;
  });
  return inside;
}

bool _changes(Element element) {
  var found = false;
  void visit(Element child) {
    final widget = child.widget;
    if (widget is Icon && _changing.contains(widget.icon)) found = true;
    if (!found) child.visitChildren(visit);
  }

  element.visitChildren(visit);
  return found;
}

String _label(Element element) {
  String? text;
  void visit(Element child) {
    final widget = child.widget;
    if (widget is Text) text ??= widget.data;
    if (text == null) child.visitChildren(visit);
  }

  element.visitChildren(visit);
  return text ?? '';
}
