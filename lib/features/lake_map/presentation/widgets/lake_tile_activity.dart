import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// A small spinner while lake tiles are on their way (issue #6036): the
/// view reads them per lake as the diver moves, and parts of it can stay
/// empty until they arrive.
///
/// It keeps its place when hidden, so what sits beside it does not move,
/// and it never takes a touch: scrolling and zooming pass through. It stays
/// a moment after loading stops, so tiles arriving one after the other do
/// not make it flicker.
class LakeTileActivity extends StatefulWidget {
  const LakeTileActivity({
    super.key,
    required this.loading,
    this.linger = const Duration(milliseconds: 400),
  });

  /// Whether tiles are being fetched or built.
  final ValueListenable<bool> loading;

  /// How long the spinner stays after loading stops.
  final Duration linger;

  /// Side of the spinner.
  static const double size = 16;

  @override
  State<LakeTileActivity> createState() => _LakeTileActivityState();
}

class _LakeTileActivityState extends State<LakeTileActivity> {
  late bool _shown = widget.loading.value;
  Timer? _hide;

  @override
  void initState() {
    super.initState();
    widget.loading.addListener(_changed);
  }

  @override
  void didUpdateWidget(LakeTileActivity old) {
    super.didUpdateWidget(old);
    if (old.loading != widget.loading) {
      old.loading.removeListener(_changed);
      widget.loading.addListener(_changed);
      _changed();
    }
  }

  @override
  void dispose() {
    _hide?.cancel();
    widget.loading.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (widget.loading.value) {
      _hide?.cancel();
      _hide = null;
      if (!_shown) setState(() => _shown = true);
    } else if (_shown && _hide == null) {
      _hide = Timer(widget.linger, () {
        _hide = null;
        if (mounted) setState(() => _shown = false);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: SizedBox.square(
        dimension: LakeTileActivity.size,
        child: _shown ? const CircularProgressIndicator(strokeWidth: 2) : null,
      ),
    );
  }
}
