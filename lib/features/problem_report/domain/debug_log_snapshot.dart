/// The debug log as one visit to the preview shows and sends it. Nothing
/// changes it: what the diver has read is what leaves the device.
class DebugLogSnapshot {
  const DebugLogSnapshot({
    required this.text,
    required this.lineCount,
    required this.bytes,
    this.first,
    this.last,
  });

  /// Everything that is sent, the header included.
  final String text;

  /// How many lines of the log are in it, without the header.
  final int lineCount;

  /// The size of [text] in UTF-8.
  final int bytes;

  /// When the oldest and the newest entry were written, in local time.
  final DateTime? first;
  final DateTime? last;

  /// Whether there is nothing to send.
  bool get isEmpty => lineCount == 0;
}
