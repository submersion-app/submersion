import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/shared/haptics/app_haptics.dart';

/// The least height of the Dive day page's primary button (issue #6052).
/// Far above the platform's minimum touch size on purpose: it is hit with
/// wet or gloved hands, on a moving boat, without aiming.
const double kDiveDayPrimaryMinHeight = 160;

/// The share of the screen's height the primary button takes when that is
/// more than [kDiveDayPrimaryMinHeight]: a quarter of a phone in portrait.
const double kDiveDayPrimaryScreenShare = 0.25;

/// The least height of a secondary button on the Dive day page: still easy
/// to hit, but plainly second to the primary.
const double kDiveDaySecondaryMinHeight = 64;

/// The primary button's icon, sized to be read at arm's length.
const double _primaryIconSize = 48;

final _log = LoggerService.forClass(DiveDayActionButton);

/// A Dive day button: the one big thing to do next ([primary]), or a
/// smaller thing beside it.
///
/// While [onPressed] runs the button is disabled, so a second tap from a
/// wet finger cannot mark twice. A null [onPressed] disables it. An error
/// [onPressed] lets through is logged and the button comes back.
class DiveDayActionButton extends StatefulWidget {
  const DiveDayActionButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.primary = true,
    this.caption,
  });

  final String label;
  final IconData icon;
  final Future<void> Function()? onPressed;
  final bool primary;

  /// A line under the label, such as the time since surfacing.
  final String? caption;

  @override
  State<DiveDayActionButton> createState() => _DiveDayActionButtonState();
}

class _DiveDayActionButtonState extends State<DiveDayActionButton> {
  bool _running = false;

  Future<void> _press() async {
    final action = widget.onPressed;
    if (action == null || _running) return;
    if (widget.primary) AppHaptics.of(context).confirm();
    setState(() => _running = true);
    try {
      await action();
    } catch (e, stackTrace) {
      // Nothing awaits a button's callback, so what a caller let through is
      // logged here rather than left unhandled. A caller that has something
      // to tell the diver catches it first.
      _log.error('A Dive day action failed', error: e, stackTrace: stackTrace);
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final enabled = widget.onPressed != null && !_running;
    final onPressed = enabled ? _press : null;
    final caption = widget.caption;

    if (!widget.primary) {
      return FilledButton.tonal(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          minimumSize: const Size(double.infinity, kDiveDaySecondaryMinHeight),
          padding: const EdgeInsets.symmetric(
            horizontal: Spacing.s16,
            vertical: Spacing.s12,
          ),
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(Radii.r16)),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(widget.icon),
            const SizedBox(width: Spacing.s12),
            Flexible(
              child: _OnButton(widget.label, theme.textTheme.titleMedium),
            ),
          ],
        ),
      );
    }

    final height = math.max(
      kDiveDayPrimaryMinHeight,
      MediaQuery.sizeOf(context).height * kDiveDayPrimaryScreenShare,
    );
    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        minimumSize: Size(double.infinity, height),
        padding: const EdgeInsets.all(Spacing.s16),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(Radii.r24)),
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(widget.icon, size: _primaryIconSize),
          const SizedBox(height: Spacing.s8),
          _OnButton(
            widget.label,
            theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          if (caption != null) ...[
            const SizedBox(height: Spacing.s4),
            _OnButton(caption, theme.textTheme.titleMedium),
          ],
        ],
      ),
    );
  }
}

/// Text on a button, in a text theme role's size and weight but the
/// button's own colour: a role carries the page's text colour, which on a
/// filled button is dark on dark. Reading the colour here, under the
/// button, also follows it when the button is disabled.
class _OnButton extends StatelessWidget {
  const _OnButton(this.text, this.role);

  final String text;
  final TextStyle? role;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: role?.copyWith(color: DefaultTextStyle.of(context).style.color),
    textAlign: TextAlign.center,
  );
}
