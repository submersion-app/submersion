import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dashboard/presentation/home_panel_accent.dart';
import 'package:submersion/features/dashboard/presentation/home_panels.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_bar_edge_axis.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_panel_empty.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// The most a row grows to, in logical pixels: fixed per class, grown with
/// the text scale up to 1.6 times so larger text has room without rows
/// running away. A row of lists closes up under them (issue #5818).
double homeRowHeight(HomePanelHeight height, BuildContext context) {
  final base = switch (height) {
    HomePanelHeight.short => 96.0,
    HomePanelHeight.medium => 180.0,
    HomePanelHeight.tall => 260.0,
    HomePanelHeight.extraTall => 392.0,
  };
  final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6);
  return base * scale;
}

/// The height one line of text in [style] takes under [context], at the
/// diver's text size.
double homeTextLineHeight(BuildContext context, TextStyle? style) {
  final painter = TextPainter(
    text: TextSpan(text: ' ', style: homeChartMeasureStyle(context, style)),
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final height = painter.height;
  painter.dispose();
  return height;
}

/// The frame every Home panel shares: the theme's card with an accent icon and
/// a sentence-case title, optional trailing text, and content that fills
/// the rest of the panel's fixed height. The accent is the colour of the
/// area the panel opens; charts and large numbers inside read it through
/// [HomePanel.accentOf]. The whole box is one tap target, and it reads to
/// assistive technology as its title and headline value, so a chart is
/// never the only carrier of a number.
class HomePanel extends StatefulWidget {
  final String title;

  /// Drawn before the title, in the accent.
  final IconData icon;

  /// The [HomeAccentKeys] area this panel belongs to.
  final String accentKey;
  final String? trailing;

  /// The panel's headline in words, for screen readers.
  final String semanticsValue;
  final VoidCallback? onTap;
  final Widget child;

  /// Inner padding; a full-bleed panel (the map) passes zero.
  final EdgeInsetsGeometry padding;

  /// How the content meets the panel's height: [HomePanelFit.fill] gives it
  /// exactly the space left (charts that expand into it), while
  /// [HomePanelFit.clip] lets it take its natural height and cuts off what
  /// does not fit (lists of rows), so large text never overflows. Given
  /// room to spare, a clip panel ends under its content rather than filling
  /// it, so a short list leaves no blank band (issue #5818).
  final HomePanelFit fit;

  const HomePanel({
    required this.title,
    required this.icon,
    required this.accentKey,
    required this.semanticsValue,
    required this.child,
    this.trailing,
    this.onTap,
    this.padding = _defaultPadding,
    this.fit = HomePanelFit.fill,
    super.key,
  });

  static const _defaultPadding = EdgeInsets.fromLTRB(10, 8, 10, 10);
  static const double _iconSize = 16;
  static const double _titleGap = 6;

  // A tight line height keeps the title row as tall as the old small
  // capitals one, so panels sized for it keep their content.
  static TextStyle? _titleStyle(ThemeData theme) =>
      theme.textTheme.titleSmall?.copyWith(
        color: theme.colorScheme.onSurface,
        fontWeight: FontWeight.w500,
        height: 1.15,
      );

  /// The height a panel with the usual padding needs to show [content]
  /// pixels of content under its title, for a row sized to its text.
  static double heightAround(BuildContext context, double content) =>
      _defaultPadding.vertical +
      math.max(
        _iconSize,
        homeTextLineHeight(context, _titleStyle(Theme.of(context))),
      ) +
      _titleGap +
      content;

  /// The accent of the panel [context] sits in, or null outside a panel.
  static Color? accentOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_HomePanelScope>()?.accent;

  /// The height a [HomePanelFit.clip] panel shows of the content
  /// [context] sits in, or null outside one. Content there lays out at its
  /// own height, so this is how a list can tell which rows the panel shows
  /// whole (`HomeWholeRows`).
  static double? bodyHeightOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_HomePanelRoom>()?.height;

  @override
  State<HomePanel> createState() => _HomePanelState();
}

class _HomePanelState extends State<HomePanel> {
  /// The panel's own focus, watched so the panel rebuilds as focus moves
  /// onto it, into its content, or away.
  final FocusNode _focus = FocusNode(debugLabel: 'HomePanel');

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocusChange);
  }

  @override
  void dispose() {
    _focus
      ..removeListener(_onFocusChange)
      ..dispose();
    super.dispose();
  }

  void _onFocusChange() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final accent = homeAccent(theme, widget.accentKey);
    final header = Row(
      children: [
        Icon(widget.icon, size: HomePanel._iconSize, color: accent),
        const SizedBox(width: 6),
        Flexible(
          // The panel's own label already says the title, so the drawn
          // title is not read a second time; the trailing facts are.
          child: ExcludeSemantics(
            child: Text(
              widget.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: HomePanel._titleStyle(theme),
            ),
          ),
        ),
        if (widget.trailing != null) ...[
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              widget.trailing!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ],
    );
    // A plain Card, as Quick Actions is (issue #5258), so every panel takes
    // the theme's own card: its colour, corners and shadow, and an edge only
    // where the theme gives its cards one. The panel's own Semantics below
    // is the node a screen reader hears, so the card adds none.
    // The panel draws its own focus wash, only while it holds focus itself.
    // An InkWell counts a focused descendant as its own focus, so a postcard
    // or row focused inside it (where focus comes back after the page it
    // opened closes) greyed the whole panel (issue #5258). The InkWell's
    // wash cannot be switched off later: its fade is fixed when it appears.
    final clip = widget.fit == HomePanelFit.clip;
    final focused =
        _focus.hasPrimaryFocus &&
        FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
    final box = Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      semanticContainer: false,
      color: focused
          ? Color.alphaBlend(
              theme.focusColor,
              theme.cardTheme.color ?? scheme.surfaceContainerLow,
            )
          : null,
      child: InkWell(
        focusNode: _focus,
        focusColor: Colors.transparent,
        onTap: widget.onTap,
        child: Padding(
          padding: widget.padding,
          child: Column(
            mainAxisSize: clip ? MainAxisSize.min : MainAxisSize.max,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.padding == EdgeInsets.zero)
                Padding(padding: const EdgeInsets.all(8), child: header)
              else
                header,
              SizedBox(
                height: widget.padding == EdgeInsets.zero
                    ? 0
                    : HomePanel._titleGap,
              ),
              Flexible(
                fit: clip ? FlexFit.loose : FlexFit.tight,
                child: ClipRect(
                  child: _HomePanelScope(
                    accent: accent,
                    child: clip
                        ? _Overflowing(child: widget.child)
                        : widget.child,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    // The panel reads as its title and headline, and rows or tiles inside
    // it stay their own nodes, so each keeps its own action.
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: widget.semanticsValue.isEmpty
          ? widget.title
          : '${widget.title}, ${widget.semanticsValue}',
      child: box,
    );
  }
}

enum HomePanelFit { fill, clip }

/// Hands a panel's accent to the charts and numbers inside it.
class _HomePanelScope extends InheritedWidget {
  final Color accent;

  const _HomePanelScope({required this.accent, required super.child});

  @override
  bool updateShouldNotify(_HomePanelScope old) => old.accent != accent;
}

/// Lets content taller than the panel lay out at its own height and be
/// clipped by the panel, instead of throwing an overflow. Shorter content
/// keeps its own height, so the panel can close up under it.
class _Overflowing extends StatelessWidget {
  final Widget child;

  const _Overflowing({required this.child});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => _HomePanelRoom(
      height: constraints.maxHeight,
      child: OverflowBox(
        alignment: Alignment.topLeft,
        fit: OverflowBoxFit.deferToChild,
        minHeight: 0,
        maxHeight: double.infinity,
        maxWidth: math.max(constraints.maxWidth, 0),
        child: child,
      ),
    ),
  );
}

/// The most room a clip panel offers its content, for content that holds
/// the panel's full height whatever it shows.
class _HomePanelRoom extends InheritedWidget {
  final double height;

  const _HomePanelRoom({required this.height, required super.child});

  @override
  bool updateShouldNotify(_HomePanelRoom old) => old.height != height;
}

/// Holds a clip panel at its full height while [child] (loading, an error,
/// the empty invitation) sits at the top as it would in a list, so the row
/// does not close up and then jump open as the data arrives. Outside a clip
/// panel, [child] as it is.
class _FullHeight extends StatelessWidget {
  final Widget child;

  const _FullHeight({required this.child});

  @override
  Widget build(BuildContext context) {
    final height = context
        .dependOnInheritedWidgetOfExactType<_HomePanelRoom>()
        ?.height;
    if (height == null || !height.isFinite) return child;
    // A stack, not a fixed box: content taller than the room (an invitation
    // with its button at large text) grows past it and the panel clips it,
    // where a fixed Column would overflow.
    return Stack(
      fit: StackFit.passthrough,
      children: [
        SizedBox(height: height),
        child,
      ],
    );
  }
}

/// An always-on panel's content for an [AsyncValue]: a quiet bar while
/// loading, one line on error, the empty invitation when [isEmpty], else
/// [builder]. With an [emptyIcon] the invitation is a [HomePanelEmpty]
/// (with [emptyAction]'s button where there is one); without, one line.
class HomePanelAsync<T> extends StatelessWidget {
  final AsyncValue<T> value;
  final bool Function(T value) isEmpty;
  final String emptyText;

  /// The empty invitation's icon, normally the panel's own.
  final IconData? emptyIcon;

  /// What the diver can do about the emptiness, if anything.
  final HomePanelEmptyAction? emptyAction;
  final Widget Function(T value) builder;

  const HomePanelAsync({
    required this.value,
    required this.isEmpty,
    required this.emptyText,
    required this.builder,
    this.emptyIcon,
    this.emptyAction,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    return value.when(
      skipLoadingOnReload: true,
      data: (v) => !isEmpty(v)
          ? builder(v)
          : _FullHeight(
              child: emptyIcon != null
                  ? HomePanelEmpty(
                      icon: emptyIcon!,
                      text: emptyText,
                      action: emptyAction,
                    )
                  : Align(
                      alignment: Alignment.centerLeft,
                      child: Text(emptyText, style: muted, maxLines: 2),
                    ),
            ),
      loading: () => const _FullHeight(
        child: Align(
          alignment: Alignment.topCenter,
          child: LinearProgressIndicator(minHeight: 2),
        ),
      ),
      error: (_, _) => _FullHeight(
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(context.l10n.dashboard_panel_loadError, style: muted),
        ),
      ),
    );
  }
}
