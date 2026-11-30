import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/backdrop_color.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/providers/list_profile_cursor_provider.dart';
import 'package:submersion/features/dive_log/presentation/utils/mini_profile_geometry.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_profile_chart.dart';

/// The dive list's mini profile, scrubbable (issue #5223).
///
/// Hovering it with a mouse, or dragging sideways across it with a finger
/// or a pressed mouse, moves [listProfileCursorProvider] to that moment of the dive; the dive
/// detail page passes it on to its charts and cards. Wherever that cursor
/// is on this dive, from here or from the detail page, a dot marks it on
/// the curve. A tap still reaches the row, and a vertical drag or a
/// trackpad scroll still scrolls the list.
///
/// The curve is the unchanged [DiveProfileMiniChart]; the dot sits in its
/// own layer above it, so a moving cursor repaints only the dot.
class DiveListMiniProfile extends ConsumerStatefulWidget {
  const DiveListMiniProfile({
    super.key,
    required this.diveId,
    required this.profile,
    required this.height,
    this.color,
  });

  final String diveId;

  /// The series the curve draws: the list's downsampled summary.
  final List<DiveProfilePoint> profile;
  final double height;

  /// The curve's and the dot's colour; [ColorScheme.primary] when null.
  final Color? color;

  @override
  ConsumerState<DiveListMiniProfile> createState() =>
      _DiveListMiniProfileState();
}

class _DiveListMiniProfileState extends ConsumerState<DiveListMiniProfile> {
  /// Kept from [initState]: [dispose] may need to clear the cursor after
  /// [ref] can no longer be used.
  late final ProviderContainer _container;
  late MiniProfileGeometry _geometry;

  /// The device of the drag under way, if any.
  PointerDeviceKind? _dragKind;

  @override
  void initState() {
    super.initState();
    _container = ref.container;
    _geometry = MiniProfileGeometry.of(widget.profile);
  }

  @override
  void didUpdateWidget(DiveListMiniProfile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.profile, widget.profile)) {
      _geometry = MiniProfileGeometry.of(widget.profile);
    }
  }

  bool get _ownsCursor =>
      _container.read(listProfileCursorProvider)?.diveId == widget.diveId;

  void _scrubTo(Offset local) {
    final width = context.size?.width ?? 0;
    final next = (
      diveId: widget.diveId,
      seconds: _geometry.secondsAtX(local.dx, width),
    );
    final cursor = _container.read(listProfileCursorProvider.notifier);
    if (cursor.state != next) cursor.state = next;
  }

  void _release() {
    if (_ownsCursor) {
      _container.read(listProfileCursorProvider.notifier).state = null;
    }
  }

  /// A finger's lift clears the cursor. A mouse released over the profile
  /// is still hovering it, so the hover keeps the cursor; one released off
  /// it already had its exit, which the drag's last moves wrote over.
  void _endDrag(DragEndDetails details) {
    final kind = _dragKind;
    _dragKind = null;
    final inside = (Offset.zero & (context.size ?? Size.zero)).contains(
      details.localPosition,
    );
    if (kind == PointerDeviceKind.mouse && inside) return;
    _release();
  }

  @override
  void dispose() {
    // A row scrolled out of the list mid-hover gets no exit, and would leave
    // the detail pane's cursor stuck. A provider cannot change while the
    // tree is being torn down, so the clear waits for a post-frame callback:
    // one added now runs before the mouse tracker's, so a row remounted
    // under a still mouse re-enters after the clear, not before it.
    if (_ownsCursor) {
      final container = _container;
      final diveId = widget.diveId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        try {
          final cursor = container.read(listProfileCursorProvider.notifier);
          if (cursor.state?.diveId == diveId) cursor.state = null;
        } on StateError {
          // The container went with the row (the app or a test tore the
          // scope down): there is no cursor left to clear.
        }
      });
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? Theme.of(context).colorScheme.primary;
    return MouseRegion(
      onEnter: (event) => _scrubTo(event.localPosition),
      onHover: (event) => _scrubTo(event.localPosition),
      onExit: (_) => _release(),
      child: GestureDetector(
        // A pressed mouse sends no hover, so it drags as a finger does. A
        // trackpad's two-finger pan must keep scrolling the list.
        supportedDevices: const {
          PointerDeviceKind.touch,
          PointerDeviceKind.mouse,
          PointerDeviceKind.stylus,
          PointerDeviceKind.invertedStylus,
        },
        onHorizontalDragStart: (details) {
          _dragKind = details.kind;
          _scrubTo(details.localPosition);
        },
        onHorizontalDragUpdate: (details) => _scrubTo(details.localPosition),
        onHorizontalDragEnd: _endDrag,
        onHorizontalDragCancel: () {
          _dragKind = null;
          _release();
        },
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            DiveProfileMiniChart(
              profile: widget.profile,
              height: widget.height,
              color: color,
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: _CursorDot(
                    diveId: widget.diveId,
                    geometry: _geometry,
                    color: color,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The dot, rebuilt alone when this dive's cursor moves.
class _CursorDot extends ConsumerWidget {
  const _CursorDot({
    required this.diveId,
    required this.geometry,
    required this.color,
  });

  final String diveId;
  final MiniProfileGeometry geometry;
  final Color color;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final seconds = ref.watch(
      listProfileCursorProvider.select(
        (cursor) => listCursorSecondsFor(cursor, diveId),
      ),
    );
    if (seconds == null) return const SizedBox.expand();
    return LayoutBuilder(
      builder: (context, constraints) => CustomPaint(
        key: const ValueKey('mini-profile-dot'),
        size: constraints.biggest,
        painter: MiniProfileDotPainter(
          center: geometry.dotOffset(seconds, constraints.biggest),
          color: color,
          // The ring punches out of the row's own card fill.
          outline: backdropColorOf(context),
        ),
      ),
    );
  }
}

/// Paints the cursor's dot at [center]: [color] with an [outline] ring, so
/// it reads on the curve's own fill and on a photo or map card background.
class MiniProfileDotPainter extends CustomPainter {
  const MiniProfileDotPainter({
    required this.center,
    required this.color,
    required this.outline,
  });

  final Offset center;
  final Color color;
  final Color outline;

  static const double radius = 3.5;
  static const double outlineWidth = 1.5;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawCircle(center, radius + outlineWidth, Paint()..color = outline);
    canvas.drawCircle(center, radius, Paint()..color = color);
  }

  @override
  bool shouldRepaint(MiniProfileDotPainter oldDelegate) =>
      oldDelegate.center != center ||
      oldDelegate.color != color ||
      oldDelegate.outline != outline;
}
