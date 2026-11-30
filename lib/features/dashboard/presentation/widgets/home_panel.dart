import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dashboard/presentation/home_panel_accent.dart';
import 'package:submersion/features/dashboard/presentation/home_panels.dart';
import 'package:submersion/features/dashboard/presentation/widgets/home_panel_empty.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// A row's height in logical pixels: fixed per class, grown with the text
/// scale up to 1.6 times so larger text has room without rows running away.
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

/// The frame every Home panel shares: a lifted box with an accent icon and
/// a sentence-case title, optional trailing text, and content that fills
/// the rest of the panel's fixed height. The accent is the colour of the
/// area the panel opens; charts and large numbers inside read it through
/// [HomePanel.accentOf]. The whole box is one tap target, and it reads to
/// assistive technology as its title and headline value, so a chart is
/// never the only carrier of a number.
class HomePanel extends StatelessWidget {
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

  /// How the content meets the panel's fixed height: [HomePanelFit.fill]
  /// gives it exactly the space left (charts that expand into it), while
  /// [HomePanelFit.clip] lets it take its natural height and cuts off what
  /// does not fit (lists of rows), so large text never overflows.
  final HomePanelFit fit;

  const HomePanel({
    required this.title,
    required this.icon,
    required this.accentKey,
    required this.semanticsValue,
    required this.child,
    this.trailing,
    this.onTap,
    this.padding = const EdgeInsets.fromLTRB(10, 8, 10, 10),
    this.fit = HomePanelFit.fill,
    super.key,
  });

  /// The accent of the panel [context] sits in, or null outside a panel.
  static Color? accentOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_HomePanelScope>()?.accent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final accent = homeAccent(theme, accentKey);
    // A tight line height keeps the title row as tall as the old small
    // capitals one, so panels sized for it keep their content.
    final titleStyle = theme.textTheme.titleSmall?.copyWith(
      color: scheme.onSurface,
      fontWeight: FontWeight.w500,
      height: 1.15,
    );
    final header = Row(
      children: [
        Icon(icon, size: 16, color: accent),
        const SizedBox(width: 6),
        Flexible(
          // The panel's own label already says the title, so the drawn
          // title is not read a second time; the trailing facts are.
          child: ExcludeSemantics(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: titleStyle,
            ),
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              trailing!,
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
    // Lifted off the page by a hairline as well as the fill: the low
    // container colour alone drops to about 1.04 contrast from the page in
    // the light presets, and the outline keeps each panel's edge.
    final box = Material(
      color: homePanelFill(theme),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (padding == EdgeInsets.zero)
                Padding(padding: const EdgeInsets.all(8), child: header)
              else
                header,
              SizedBox(height: padding == EdgeInsets.zero ? 0 : 6),
              Expanded(
                child: ClipRect(
                  child: _HomePanelScope(
                    accent: accent,
                    child: fit == HomePanelFit.clip
                        ? _Overflowing(child: child)
                        : child,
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
      label: semanticsValue.isEmpty ? title : '$title, $semanticsValue',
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
/// clipped by the panel, instead of throwing an overflow.
class _Overflowing extends StatelessWidget {
  final Widget child;

  const _Overflowing({required this.child});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => OverflowBox(
      alignment: Alignment.topLeft,
      minHeight: 0,
      maxHeight: double.infinity,
      maxWidth: math.max(constraints.maxWidth, 0),
      child: child,
    ),
  );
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
          : emptyIcon != null
          ? HomePanelEmpty(
              icon: emptyIcon!,
              text: emptyText,
              action: emptyAction,
            )
          : Align(
              alignment: Alignment.centerLeft,
              child: Text(emptyText, style: muted, maxLines: 2),
            ),
      loading: () => const Align(
        alignment: Alignment.topCenter,
        child: LinearProgressIndicator(minHeight: 2),
      ),
      error: (_, _) => Align(
        alignment: Alignment.centerLeft,
        child: Text(context.l10n.dashboard_panel_loadError, style: muted),
      ),
    );
  }
}
