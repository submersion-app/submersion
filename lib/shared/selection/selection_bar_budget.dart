import 'package:flutter/material.dart';

/// How much of the selection bar's width the fixed parts take, so the bar can
/// tell how many surface extras still fit inline (issue #5188).
///
/// Without that cap a phone-width [AppBar] lays its actions over the leading
/// close button, which then cannot be tapped, hides the selected count and
/// clips the overflow button off the right edge.
///
/// Every width is read from the theme and the title is measured in the style
/// it renders in, so the budget follows the same numbers the layout uses: a
/// desktop's shrink-wrapped tap targets, a larger text scale, a longer
/// translation of "N selected".
@immutable
class SelectionBarBudget {
  /// Width of one control: an [IconButton] or the overflow
  /// [PopupMenuButton]. Both size to the same box.
  final double controlWidth;

  /// Everything that is not a control after the leading one: the close
  /// button, the gaps around the title, the title itself and any padding
  /// around the actions.
  final double reservedWidth;

  const SelectionBarBudget({
    required this.controlWidth,
    required this.reservedWidth,
  });

  /// Width of an icon button whose tap target is not padded out: the 24 dp
  /// icon plus 8 dp padding on each side, which no visual density shrinks.
  static const double _shrinkWrappedControlWidth = 40;

  /// The title scale an [AppBar] clamps its title to.
  static const double _maxAppBarTitleScale = 1.34;

  /// The budget for an [AppBar] with the given [title] text, read from the
  /// ambient theme the same way [AppBar] reads it.
  factory SelectionBarBudget.appBar(BuildContext context, String title) {
    final theme = Theme.of(context);
    final appBarTheme = AppBarTheme.of(context);
    final middleSpacing =
        appBarTheme.titleSpacing ?? NavigationToolbar.kMiddleSpacing;
    final actionsPadding =
        appBarTheme.actionsPadding?.resolve(Directionality.of(context)) ??
        EdgeInsets.zero;
    final titleWidth = _measure(
      context,
      title,
      appBarTheme.titleTextStyle ?? theme.textTheme.titleLarge,
      MediaQuery.textScalerOf(
        context,
      ).clamp(maxScaleFactor: _maxAppBarTitleScale),
    );
    return SelectionBarBudget(
      controlWidth: controlWidthOf(theme),
      reservedWidth:
          (appBarTheme.leadingWidth ?? kToolbarHeight) +
          2 * middleSpacing +
          titleWidth +
          actionsPadding.horizontal,
    );
  }

  /// The budget for the pane shell: a close button, a [gap], the [title] in
  /// the body style a [Material] gives its children, then the controls.
  factory SelectionBarBudget.pane(
    BuildContext context,
    String title, {
    required double gap,
  }) {
    final theme = Theme.of(context);
    final controlWidth = controlWidthOf(theme);
    final titleWidth = _measure(
      context,
      title,
      theme.textTheme.bodyMedium,
      MediaQuery.textScalerOf(context),
    );
    return SelectionBarBudget(
      controlWidth: controlWidth,
      reservedWidth: controlWidth + gap + titleWidth,
    );
  }

  /// Width an icon button takes in [theme]: the padded minimum tap target on
  /// touch platforms, the bare button where targets are shrink-wrapped
  /// (desktop).
  static double controlWidthOf(ThemeData theme) =>
      theme.materialTapTargetSize == MaterialTapTargetSize.padded
      ? kMinInteractiveDimension
      : _shrinkWrappedControlWidth;

  static double _measure(
    BuildContext context,
    String text,
    TextStyle? style,
    TextScaler textScaler,
  ) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      textScaler: textScaler,
      maxLines: 1,
    )..layout();
    final width = painter.width.ceilToDouble();
    painter.dispose();
    return width;
  }

  /// How many of [actionCount] extras render inline at [width], at most
  /// [maxInline].
  ///
  /// Select all and deselect all always render, so they always take their
  /// two slots. The overflow button is budgeted whenever it renders: always
  /// with [hasDelete], otherwise once an extra no longer fits inline.
  int inlineCount({
    required double width,
    required int maxInline,
    required int actionCount,
    required bool hasDelete,
  }) {
    final wanted = maxInline.clamp(0, actionCount);
    if (!width.isFinite) return wanted;

    int fitting({required bool withOverflow}) {
      final controls = withOverflow ? 3 : 2;
      final room = width - reservedWidth - controls * controlWidth;
      return room <= 0 ? 0 : (room / controlWidth).floor();
    }

    final overflowAnyway = hasDelete || wanted < actionCount;
    if (!overflowAnyway && fitting(withOverflow: false) >= wanted) {
      return wanted;
    }
    final fit = fitting(withOverflow: true);
    return fit < wanted ? fit : wanted;
  }
}
