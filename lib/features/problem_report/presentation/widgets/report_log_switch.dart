import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/features/settings/presentation/providers/debug_mode_provider.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Lets the diver send the debug log with a bug report, and says how to get a
/// more useful one.
class ReportLogSwitch extends ConsumerStatefulWidget {
  const ReportLogSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.isBrowser = kIsWeb,
  });

  final bool value;
  final ValueChanged<bool> onChanged;

  /// Whether the log lives only as long as the page.
  final bool isBrowser;

  @override
  ConsumerState<ReportLogSwitch> createState() => _ReportLogSwitchState();
}

class _ReportLogSwitchState extends ConsumerState<ReportLogSwitch> {
  /// Keeps the advice on screen after debug mode was turned on from here.
  bool _hasTurnedOnDebugMode = false;

  void _turnOnDebugMode() {
    setState(() => _hasTurnedOnDebugMode = true);
    ref.read(debugModeNotifierProvider.notifier).enable();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final isDebugMode = ref.watch(debugModeNotifierProvider);
    return Padding(
      padding: const EdgeInsets.only(bottom: Spacing.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.problemReport_logSwitch),
            subtitle: Text(l10n.problemReport_logSwitchNote),
            value: widget.value,
            onChanged: widget.onChanged,
          ),
          if (widget.value) ...[
            if (!isDebugMode)
              _Advice(
                text: l10n.problemReport_logDetailOff,
                action: TextButton(
                  onPressed: _turnOnDebugMode,
                  child: Text(l10n.settings_debugLog_detailOffAction),
                ),
              )
            else if (_hasTurnedOnDebugMode)
              _Advice(text: l10n.problemReport_logDetailOn),
            if (widget.isBrowser)
              _Advice(text: l10n.problemReport_logBrowserNote),
          ],
        ],
      ),
    );
  }
}

class _Advice extends StatelessWidget {
  const _Advice({required this.text, this.action});

  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      margin: const EdgeInsets.only(top: Spacing.s8),
      padding: const EdgeInsets.all(Spacing.s12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(Radii.r12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.info_outline,
                size: 20,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: Spacing.s8),
              Expanded(
                child: Text(
                  text,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          if (action != null)
            Align(alignment: AlignmentDirectional.centerEnd, child: action),
        ],
      ),
    );
  }
}
