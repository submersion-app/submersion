import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/shared/models/subtitle_text.dart';
import 'package:submersion/shared/widgets/section_title_toggle.dart';

/// Where a list's header title is being shown.
enum SectionHeaderSlot {
  /// The phone layout's app bar.
  appBar,

  /// The compact bar over a desktop master-detail list pane.
  pane,

  /// The table-mode header.
  table,
}

/// What a list header shows in place of its own plain title, such as a
/// section switch that names two lists (Training's Certifications | Courses,
/// issue #3437).
///
/// A header given one moves its action icons to a row under the title on
/// phone, where a switch of two names and the icons do not fit one row, and
/// in the desktop pane when [paneTitleWidth] says they do not fit there
/// either. The table header is wide enough for one.
class SectionHeaderTitle {
  const SectionHeaderTitle({
    required this.build,
    required this.appBarHeight,
    this.appBarTitleWidth,
    this.paneTitleWidth,
    this.titleTextInset,
    this.appBarPin,
  });

  /// The title for [slot]; [subtitle] is the list's own entry count, or null
  /// where the slot shows none.
  final Widget Function(
    BuildContext context,
    SectionHeaderSlot slot,
    SubtitleText? subtitle,
  )
  build;

  /// The phone app bar's toolbar height for the title [build] gives there.
  final double Function(BuildContext context, SubtitleText? subtitle)
  appBarHeight;

  /// The width the phone app bar's title needs, so the bar can put its
  /// actions beside it when both fit (#5947). Null always gives the actions
  /// a row of their own.
  final double Function(BuildContext context)? appBarTitleWidth;

  /// The width the pane title needs, so the pane bar can keep it and the
  /// icons on one row when both fit. Null always gives the icons a row of
  /// their own.
  final double Function(BuildContext context)? paneTitleWidth;

  /// How far in from the title's leading edge its first word's text starts,
  /// for a row under the title that lines up with it (Media's section tabs,
  /// #3631). Null when the text starts at the edge.
  final double Function(BuildContext context, WidgetRef ref)? titleTextInset;

  /// Wraps the phone app bar so a host that slides the list sideways can
  /// hold the bar still, as Training's tabs do. Null leaves it as it is.
  final PreferredSizeWidget Function(PreferredSizeWidget bar)? appBarPin;

  /// [bar], wrapped by [appBarPin] when there is one. A list hands this
  /// every bar its phone layout shows, the selection bar included.
  PreferredSizeWidget pinAppBar(PreferredSizeWidget bar) =>
      appBarPin?.call(bar) ?? bar;
}

/// The phone app bar's second row, holding [actions] at the trailing edge.
PreferredSizeWidget sectionHeaderActionsRow(List<Widget> actions) =>
    PreferredSize(
      preferredSize: const Size.fromHeight(kMinInteractiveDimension),
      child: Row(children: [const Spacer(), ...actions]),
    );

/// Window height below which a phone header keeps to a single toolbar row: a
/// phone in landscape, where every header row is taken from a list that
/// already shares the height with the system and navigation bars (#5947).
/// No tablet is this low in either orientation.
const double kCompactHeaderHeight = 480;

/// Whether the window is low enough that a phone header keeps to one row.
bool isCompactHeaderHeight(BuildContext context) =>
    MediaQuery.sizeOf(context).height < kCompactHeaderHeight;

/// The narrowest an inline row (see [sectionHeaderPhoneAppBar]) may get
/// before it moves back under the bar: room for about one chip or tab.
const double kSectionHeaderInlineMinWidth = 120;

/// Room an app bar action takes: an icon button's touch target.
const double _appBarActionWidth = kMinInteractiveDimension;

/// Slack at the bar's trailing edge for the actions' own padding.
const double _appBarTrailingSlack = 8;

/// Whether [header]'s switch and [actionCount] actions fit side by side in a
/// phone app bar [width] wide, with [inlineMinWidth] left between them when
/// the bar is to hold an inline row as well.
///
/// Errs towards two rows: a bar that decides wrongly gets a second row it did
/// not need, never a clipped name.
bool sectionHeaderActionsFit(
  BuildContext context, {
  required SectionHeaderTitle header,
  required int actionCount,
  required double width,
  double inlineMinWidth = 0,
}) {
  final titleWidth = header.appBarTitleWidth?.call(context);
  if (titleWidth == null) return false;
  return SectionTitleToggle.appBarTitleSpacing +
          titleWidth +
          inlineMinWidth +
          actionCount * _appBarActionWidth +
          _appBarTrailingSlack <=
      width;
}

/// Whether a phone app bar from [sectionHeaderPhoneAppBar] holds the inline
/// row it is given. A list that hands one over leaves that row out of its
/// body when this is true.
bool sectionHeaderHoldsInline(
  BuildContext context, {
  required SectionHeaderTitle header,
  required int actionCount,
  required double width,
}) =>
    isCompactHeaderHeight(context) &&
    sectionHeaderActionsFit(
      context,
      header: header,
      actionCount: actionCount,
      width: width,
      inlineMinWidth: kSectionHeaderInlineMinWidth,
    );

/// The phone app bar of a list titled by [header], [width] wide (#5947).
///
/// At compact height (see [isCompactHeaderHeight]) the bar keeps to one
/// toolbar row where it can: [actions] sit beside the switch when they fit,
/// [subtitle], the list's entry count, is left out, and [inline], such as the
/// list's filter chips or section tabs, takes the room between the switch and
/// the actions when [sectionHeaderHoldsInline] says it fits.
///
/// Otherwise [actions] sit on a row under the switch, as they always did.
/// Only the height decides, not the width, so the tabs of one host give
/// their bars the same number of rows and the list under them does not jump
/// across a switch: a portrait Documents tab with one action would otherwise
/// drop a row that the Photos/Videos tab keeps.
AppBar sectionHeaderPhoneAppBar(
  BuildContext context, {
  required SectionHeaderTitle header,
  required SubtitleText? subtitle,
  required List<Widget> actions,
  required double width,
  Widget? inline,
}) {
  final compact = isCompactHeaderHeight(context);
  final shownSubtitle = compact ? null : subtitle;
  final title = header.build(context, SectionHeaderSlot.appBar, shownSubtitle);
  final besideTitle =
      compact &&
      sectionHeaderActionsFit(
        context,
        header: header,
        actionCount: actions.length,
        width: width,
      );
  final holdsInline =
      inline != null &&
      sectionHeaderHoldsInline(
        context,
        header: header,
        actionCount: actions.length,
        width: width,
      );
  return AppBar(
    titleSpacing: SectionTitleToggle.appBarTitleSpacing,
    toolbarHeight: header.appBarHeight(context, shownSubtitle),
    title: holdsInline
        ? Row(
            children: [
              SizedBox(width: header.appBarTitleWidth!(context), child: title),
              const SizedBox(width: Spacing.s8),
              Expanded(child: inline),
            ],
          )
        : title,
    actions: besideTitle ? actions : null,
    bottom: besideTitle ? null : sectionHeaderActionsRow(actions),
  );
}

/// A desktop pane bar's content: [title] with [actions] beside it when
/// [titleWidth] and the actions fit the bar, or [actions] on a row under it.
class SectionHeaderRows extends StatelessWidget {
  const SectionHeaderRows({
    super.key,
    required this.title,
    required this.actions,
    this.titleWidth,
  });

  final Widget title;
  final List<Widget> actions;

  /// The width [title] needs; null always puts [actions] on their own row.
  final double? titleWidth;

  /// Room each action takes: an icon button's touch target.
  static const double _actionWidth = kMinInteractiveDimension;

  /// The gap before the title, matching every other pane bar's.
  static const double _leadingGap = 8;

  @override
  Widget build(BuildContext context) {
    final width = titleWidth;
    return LayoutBuilder(
      builder: (context, constraints) {
        final oneRow =
            width != null &&
            _leadingGap + width + actions.length * _actionWidth <=
                constraints.maxWidth;
        return oneRow ? _oneRow() : _twoRows();
      },
    );
  }

  Widget _oneRow() => Row(
    children: [
      const SizedBox(width: _leadingGap),
      Expanded(
        child: Align(alignment: AlignmentDirectional.centerStart, child: title),
      ),
      ...actions,
    ],
  );

  Widget _twoRows() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(start: _leadingGap),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: title,
          ),
        ),
        Row(children: [const Spacer(), ...actions]),
      ],
    );
  }
}
