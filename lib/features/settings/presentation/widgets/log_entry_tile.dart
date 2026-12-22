import 'package:flutter/material.dart';
import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/app_colors.dart';
import 'package:submersion/core/utils/unit_formatter.dart';

/// A single log entry row in the debug log viewer.
///
/// The stamp is the entry's date in the diver's date format followed by a
/// fixed 24-hour `HH:mm:ss.SSS` time, so a log that spans several days reads
/// unambiguously (#4993).
class LogEntryTile extends ConsumerWidget {
  final LogEntry entry;

  const LogEntryTile({super.key, required this.entry});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final formatter = ref.watch(unitFormatterProvider);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Severity icon
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              _severityIcon(entry.level),
              size: 14,
              color: _severityColor(entry.level, colorScheme),
            ),
          ),
          const SizedBox(width: 6),
          // Category tag
          Builder(
            builder: (context) {
              final (:fill, :text) = categoryTagColors(
                entry.category,
                colorScheme,
              );
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(
                  color: fill,
                  borderRadius: BorderRadius.circular(3),
                ),
                child: Text(
                  entry.category.tag,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: text,
                    fontFamily: 'monospace',
                  ),
                ),
              );
            },
          ),
          const SizedBox(width: 6),
          // Timestamp
          Text(
            '${formatter.formatDate(entry.timestamp)} '
            '${_formatTime(entry.timestamp)}',
            style: TextStyle(
              fontSize: 11,
              color: colorScheme.onSurfaceVariant,
              fontFamily: 'monospace',
            ),
          ),
          const SizedBox(width: 8),
          // Message
          Expanded(
            child: Text(
              entry.message,
              style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
            ),
          ),
        ],
      ),
    );
  }

  /// Fixed 24-hour time with milliseconds, whatever the diver's time format:
  /// the millisecond ordering is what a debug log is read for.
  static String _formatTime(DateTime ts) {
    return '${ts.hour.toString().padLeft(2, '0')}:'
        '${ts.minute.toString().padLeft(2, '0')}:'
        '${ts.second.toString().padLeft(2, '0')}.'
        '${ts.millisecond.toString().padLeft(3, '0')}';
  }

  static IconData _severityIcon(LogLevel level) {
    return switch (level) {
      LogLevel.debug => Icons.bug_report_outlined,
      LogLevel.info => Icons.info_outline,
      LogLevel.warning => Icons.warning_amber,
      LogLevel.error => Icons.error_outline,
    };
  }

  static Color _severityColor(LogLevel level, ColorScheme colorScheme) {
    return switch (level) {
      LogLevel.debug => colorScheme.onSurfaceVariant,
      LogLevel.info => Colors.blue,
      LogLevel.warning => Colors.orange,
      LogLevel.error => Colors.red,
    };
  }

  /// The tag's tint and text for [category] on [scheme]. The text is the
  /// category's hue blended halfway toward [ColorScheme.onSurface], so it
  /// keeps its hue but reaches 4.5:1 on the tint in light and dark themes
  /// alike; a fixed hue fell to about 2:1 on dark surfaces (cyan on light).
  static ({Color fill, Color text}) categoryTagColors(
    LogCategory category,
    ColorScheme scheme,
  ) {
    final hue = _categoryColor(category);
    return (
      fill: hue.withValues(alpha: 0.15),
      text: Color.lerp(hue, scheme.onSurface, 0.5)!,
    );
  }

  static Color _categoryColor(LogCategory category) {
    return switch (category) {
      LogCategory.app => AppColors.logCategoryApp,
      LogCategory.bluetooth => AppColors.logCategoryBluetooth,
      LogCategory.serial => AppColors.logCategorySerial,
      LogCategory.libdc => AppColors.logCategoryLibdc,
      LogCategory.database => AppColors.logCategoryDatabase,
      LogCategory.media => AppColors.logCategoryMedia,
      LogCategory.backup => AppColors.logCategoryBackup,
    };
  }
}
