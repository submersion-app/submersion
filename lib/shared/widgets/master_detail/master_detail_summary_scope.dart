import 'package:flutter/material.dart';

import 'package:submersion/l10n/arb/app_localizations.dart';

/// Lets a master-detail list's own title take the details pane back to the
/// section's summary (issue #5330).
///
/// [MasterDetailScaffold] provides it around the master pane on a wide
/// window. [showSummary] is set only while the pane shows something other
/// than the summary (a record, or a create or edit form); it clears the
/// selection the way the scaffold's own deselect does, asking about unsaved
/// work first and remembering the pane as closed (#3301).
class MasterDetailSummaryScope extends InheritedWidget {
  const MasterDetailSummaryScope({
    super.key,
    required this.showSummary,
    required super.child,
  });

  /// Returns the details pane to the summary; null while it already shows
  /// the summary.
  final VoidCallback? showSummary;

  /// The nearest scope's [showSummary], or null outside a wide master-detail
  /// list (a phone, a full-width table) or while the summary already shows.
  static VoidCallback? of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<MasterDetailSummaryScope>()
      ?.showSummary;

  /// [of] without depending on the scope, for an event handler.
  static VoidCallback? read(BuildContext context) => context
      .getInheritedWidgetOfExactType<MasterDetailSummaryScope>()
      ?.showSummary;

  @override
  bool updateShouldNotify(MasterDetailSummaryScope oldWidget) =>
      (showSummary == null) != (oldWidget.showSummary == null);
}

/// A list's section title that, while [MasterDetailSummaryScope] offers it,
/// is a button back to the section's summary; plain [child] otherwise.
///
/// The hint is looked up without requiring localizations, so a shared title
/// pumped in a test without delegates still builds.
class MasterDetailSummaryLink extends StatelessWidget {
  const MasterDetailSummaryLink({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final showSummary = MasterDetailSummaryScope.of(context);
    if (showSummary == null) return child;
    final hint = Localizations.of<AppLocalizations>(
      context,
      AppLocalizations,
    )?.common_hint_backToSummary;
    // The title's own width, not the row it is given: a title in an Expanded
    // would otherwise turn the blank header beside it into the button.
    return Align(
      alignment: AlignmentDirectional.centerStart,
      widthFactor: 1,
      heightFactor: 1,
      // One node: the title read out as a button, not a label beside one.
      child: MergeSemantics(
        child: Semantics(
          button: true,
          hint: hint,
          onTap: showSummary,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: showSummary,
              // The hint already reads it out; the tooltip is for the pointer.
              child: hint == null
                  ? child
                  : Tooltip(
                      message: hint,
                      excludeFromSemantics: true,
                      child: child,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
