import 'package:flutter/material.dart';

import 'package:submersion/core/view_only/view_only_mode.dart';

/// The entries of a page's menu to show. All of [entries], except in a
/// view-only browser (issue #4165), which leaves out the ones whose value is
/// in [changing] and the ones that cannot be chosen: a record's operations
/// wait there for an unlock that never comes.
///
/// With [canChange] false the [changing] entries stay but are disabled: they
/// would act on another logbook than the one the page shows.
List<PopupMenuEntry<T>> logbookMenuEntries<T>(
  List<PopupMenuEntry<T>> entries, {
  Set<T> changing = const {},
  bool canChange = true,
}) {
  if (offersLogbookChanges) {
    if (canChange) return entries;
    return [
      for (final entry in entries)
        if (entry is PopupMenuItem<T> && changing.contains(entry.value))
          PopupMenuItem<T>(
            key: entry.key,
            value: entry.value,
            enabled: false,
            height: entry.height,
            padding: entry.padding,
            child: entry.child,
          )
        else
          entry,
    ];
  }
  final shown = <PopupMenuEntry<T>>[];
  for (final entry in entries) {
    if (entry is PopupMenuItem<T> &&
        (!entry.enabled || changing.contains(entry.value))) {
      continue;
    }
    // A divider only between two entries that are left.
    final divides = entry is PopupMenuDivider;
    if (divides && (shown.isEmpty || shown.last is PopupMenuDivider)) continue;
    shown.add(entry);
  }
  if (shown.isNotEmpty && shown.last is PopupMenuDivider) shown.removeLast();
  return shown;
}
